# logifos-ruby

logifos-ruby connects Ruby to the bundled logifos Rust engine. Native
transport, negotiation, MathML parsing and SVG rendering with the fonts of
each call work through it; PNG converts from the rendered SVG through the
optional svgpng gem.

## Bundled engine

The engine ships the way parsanol-ruby's does, in two tiers. Platform gems
carry the MRI extension (`lib/logifos/<ruby version>/logifos_native`), which
binds the engine through magnus and hands Ruby the response bytes directly,
and the portable engine cdylib (`lib/logifos/native/liblogifos`), which the
ffi-gem tier loads when the extension is absent (TruffleRuby, an MRI whose
extension did not build). The platform gems carry binaries for Ruby 3.2
through 4.1 — the Windows ARM64 gems 3.4 through 4.1 (no Ruby 3.2 or 3.3
build exists for Windows ARM64) — and keep the gemspec's own floor
(`>= 3.2.0`): a Ruby newer than the binaries installs the platform gem and
runs the ffi cdylib tier.
The source gem compiles the extension on install.
`Logifos::NativeRuntime.new` picks the extension when it loaded and the cdylib
otherwise, so a plain install works with no setup:

```ruby
require "logifos"

runtime = Logifos::NativeRuntime.new
capabilities = runtime.negotiate
puts capabilities.implemented_operations
puts capabilities.formula_contract.sha256
puts capabilities.limits.request_bytes
puts runtime.library.engine_version
```

`negotiate` returns a `Logifos::Capabilities` — `kind`, `abi_versions`,
`schema_versions`, `implemented_operations`, `outputs`, `formula_contract`
(a `Logifos::ContractIdentity`: `origin`, `revision`, `schema_path`, `sha256`),
`syntax_contract` and `limits` (a `Logifos::Limits` with one reader per limit:
`request_bytes`, `json_depth`, `source_bytes`, `tree_nodes`, `tree_depth`,
`font_count`, `font_bytes`, `total_font_bytes`, `response_bytes`, `glyphs`).
No result is read by hash key: every result of an operation is a typed object
with readers.

## Ractors

Ractor safety follows from the architecture, as parsanol-ruby's does, with
two kinds of state. **Global read-only content is shared:** the loaded
extension and its module functions, the frozen wire constants, and the values
the library deep-freezes and makes Ractor-shareable — the typed results
(`Capabilities`, `ContractIdentity`, `ParsedFormula`, `SvgResult`,
`ErrorDetails`, `BatchOutcome`, `BatchResult`), a `Logifos::Config`, and the
font payload of `Logifos::NativeRuntime.font` — so a parse, a configuration or
a font payload computed once can be handed to any Ractor without a copy.
**Context state is per-Ractor:** `Logifos::Context` owns the operating state
of a runtime — the engine handle (a `Logifos::NativeRuntime` binding its own
library) and the options it was built with — and is complete on its own, so it
can be created inside any Ractor. The ffi cdylib tier binds through
`FFI::DynamicLibrary` per instance, with no module-level state;
`Logifos::RactorSupport` keeps the context store per Ractor in Ruby's
Ractor-local storage (`Ractor.current[]`), shared by the Ractor's threads and
fibers and invisible to other Ractors.

The module-level API is a thin facade: each Ractor gets its own default
`Context` (`Logifos.context`), and every operation (`negotiate`, `parse`,
`parse_latex`, `render`, `render_mathml`, `render_latex`, `batch`,
`render_many`) accepts an explicit `context:` instead. Nothing crosses a
Ractor boundary:

```ruby
results = Array.new(4) do
  Ractor.new { Logifos.negotiate.implemented_operations }
end.map { |ractor| ractor.respond_to?(:value) ? ractor.value : ractor.take }
```

The extension is global state that becomes read-only once resolved:
`require "logifos"` resolves it on the main Ractor, so a worker only reads the
resolved state (a Ractor-shareable symbol) and never writes a module instance
variable. A load that does happen inside a worker still succeeds: on Ruby 3.2
and 3.3, where RubyGems refuses `require` in a non-main Ractor, the loader
falls back to the original require (the extension defines no constants, so
the load is allowed there).

Dependencies: `ffi` is bound per `Context` (each library instance lives in
the Ractor that created it); `json` and `digest/sha2` and `yaml` are loaded
eagerly at require time and their parsers and generators run inside workers;
`rb_sys` is build-time only (it compiles the extension at install). No
dependency keeps module-level mutable state.

Fonts stay caller-side: pass the OpenType MATH faces per call
(`options: { fallback_order:, fonts: }`). Building the source gem (the ruby
platform) requires Rust — rustc at least the engine's MSRV — and the `rb_sys`
gem, which the gem declares as a dependency; a prebuilt Rust toolchain is not
needed for platform gems. `LOGIFOS_FFI_LIB` names a cdylib for the ffi tier
explicitly.

`library_path:` still selects an external engine explicitly (absolute path to a
readable library). Each runtime binds its own library context and checks ABI 1,
schema 1, and the buffer/JSON feature bits before requests. Unknown feature
bits are ignored. The package version is independent of these wire versions.
Set `required_features:` to demand additional feature bits, such as
`Logifos::NativeRuntime::RENDER`.

`runtime.request(hash)` serializes an explicit wire request;
`runtime.request_bytes(string)` sends exactly the supplied JSON bytes, including
embedded NULs and invalid UTF-8, for core validation. Both return the response's
raw `result` hash on success (the low-level wire view); the operation methods
return the typed results below. Responses are copied using their exact lengths
and freed once through the library that allocated them, before Ruby decodes JSON.
No native buffer escapes to the caller.

## Rendering and per-call fonts

`runtime.parse(mathml)` parses a MathML document and returns a
`Logifos::ParsedFormula` — `model` (the Formula wire model) and
`formula_contract` (the `Logifos::ContractIdentity` the parse encoded against).

`runtime.render(formula, formula_contract:, format: :svg, options: {})` sends a
render request to the same core and returns a `Logifos::SvgResult` whose `svg`
is the document (`to_s` returns it too) and whose `receipt` (a
`Logifos::Receipt`, deep-frozen and Ractor-shareable) names what produced it:
`svg_sha256` of the document's UTF-8 bytes, the `engine_version`, the `fonts`
the layout drew on in `fallback_order` (`Logifos::ReceiptFont` with `id`,
`sha256` and `face_index`), and the `formula_contract` identity — a consumer
verifies which engine, fonts and contract produced a document from these four
fields alone: `receipt.verify?(svg)` returns true when the SHA-256 of the
document's UTF-8 bytes equals `svg_sha256`, with no engine call.
`formula_contract:` accepts a
`Logifos::ContractIdentity` or its Hash. The contract identity must come from
a parse the caller made or from the caller's pinned Formula schema; the wrapper
does not invent one. A render without fonts refuses typed with `MISSING_FONT`
at `/options/fonts`, and PNG refuses with `UNSUPPORTED_OUTPUT`.

`runtime.render_mathml(mathml, fonts:, format: :svg, options: {})` parses a
MathML document and renders the model under the contract the parse returned,
so the model and the contract always agree. Invalid MathML raises
`Logifos::EngineError` (`INVALID_SOURCE`; `TRANSFORM_FAILED` when the syntax
parses but does not transform):

```ruby
fonts = [Logifos::NativeRuntime.font(id: "stix", bytes: File.binread(font_path))]
result = runtime.render_mathml("<math><mi>x</mi></math>", fonts: fonts)
puts result.svg
```

`runtime.parse_latex(latex)` and `runtime.render_latex(latex, fonts:, ...)`
read LaTeX: the parse converts the source through plurimath's boundary into
the same Formula model, and `render_latex` renders under the contract its
parse returned:

```ruby
result = runtime.render_latex("x + 1", fonts: fonts)
puts result.svg
```

`runtime.batch(items, options: {})` runs a list of `parse`/`render` items under
one shared options block and returns a `Logifos::BatchResult` whose `items` are
`Logifos::BatchOutcome` values in request order. An outcome answers `ok?` and
carries `result` (a `ParsedFormula` or `SvgResult`) or `error` (a
`Logifos::ErrorDetails` with `code`, `message`, `path` and `stage`); a refused
item never stops the others.

`runtime.render_many(sources, fonts:, format: :svg, options: {}, config: nil,
notation: :mathml)` parses and renders many sources in batches of 64, in source
order: a batch parse under the limits alone, then a batch render under the
shared options and font set. An outcome is the rendered SVG or that source's
typed refusal, and a chunk refused a resource limit is retried per source.

`Logifos.render` accepts the render arguments plus `library_path:` for an
external engine or `context:` for an explicit `Logifos::Context`; without
either it uses the per-Ractor default context (`Logifos.context`). Retain a
`Context` (or a `NativeRuntime`) for repeated calls.

Fonts and options belong to each call. To encode caller-owned bytes:

```ruby
font = Logifos::NativeRuntime.font(id: "Primary", bytes: supplied_bytes, face_index: 0)
options = { fonts: [font], fallback_order: ["Primary"], font_size_px: 18 }
```

The helper computes SHA-256 and canonical base64 without validating font data;
the core reads each font when it renders and refuses typed when it cannot
(`INVALID_FONT`, `FONT_HASH_MISMATCH`) or when no font in the fallback order
carries a glyph the formula needs (`MISSING_GLYPH`). Pass the options to
`render(..., options: options)` or another wire request. No host fonts,
resource paths, global font mutation or implicit defaults are used by the
wrapper. Caller options are serialized without mutation and do not affect
later calls.

Core refusals raise `Logifos::EngineError`, preserving `code`, `path`, `stage`
and the diagnostic message. Library loading raises `LibraryError`; version or
feature mismatches raise `CompatibilityError`. Transport failures raise
`TransportError` with numeric `status` and symbolic `code`. Malformed response
envelopes raise `ProtocolError`. These all inherit from `Logifos::Error` and can
be rescued normally. Diagnostic messages are not stable API strings.

### Render configuration

The design of a render — the spacing, the MATH-table constants the layout
reads, the canvas and the alternative text — travels in the request's
`design` block. Author it as a YAML file and hand it to any render call as
`config:`:

```yaml
# design.yml
version: 1
math_constants:
  fraction_rule_thickness: 0.08   # any of the 51 MATH constants, in em
  axis_height: 0.28
spacing:
  scale: 1.2                      # multiplies the operator dictionary's spacing
structures:
  fraction:
    bar: false                    # the per-structure behavior defaults
canvas:
  padding_px: 4
  background: "#ffffff"
alt_text: mathml                  # the SVG <desc> carries the MathML spelling
```

```ruby
design = Logifos::Config.load("design.yml")
runtime.render_mathml(mathml, fonts: fonts, config: design)
```

`config:` accepts a `Logifos::Config`, a plain `Hash` (symbol or string keys
at any depth) or the path to a YAML file. A field the configuration does not
name keeps the font's own value, so an empty file changes nothing. The class
validates the file format and the closed set of fields (`version`,
`math_constants`, `typography`, `script_scale_percent`,
`script_script_scale_percent`, `spacing`, `structures`, `canvas`,
`alt_text`, `profile`) and raises
`Logifos::ConfigError` on an unknown field or an unsupported version; the
engine validates every constant name and value inside, and refuses typed with
the field's path — `INVALID_REQUEST` at
`/options/design/math_constants/<name>` for a name it does not know. Pass
either `config:` or `options[:design]`, never both.

## PNG output

The engine emits SVG (`format: :svg`); a PNG request is refused
`UNSUPPORTED_OUTPUT` by the engine's contract. A rendered document converts
to PNG through the `svgpng` gem (github.com/claricle/svgpng), the explicit-input
SVG-to-PNG renderer. The gem is optional — add it to your bundle to use the
conversion:

```ruby
result = runtime.render_mathml(mathml, fonts: fonts)
png = result.to_png              # a Logifos::PngResult
File.binwrite("formula.png", png.png)
png.width  # => the viewport in CSS pixels
```

`Logifos::Png.render(svg, profile: {})` converts any SVG document (bytes or
String) and returns `Logifos::PngResult` with `png` (binary String), `width`
and `height`; `Logifos::SvgResult#to_png(profile: {})` is the same conversion
on a render result. Without `svgpng` the call raises
`Logifos::MissingDependencyError`. `profile` is svgpng's profile: `:width` and
`:height` in pixels (each up to 32768, 64,000,000 pixels in total), a
decimal-string `:scale` such as `"4"` (the layout is 18 px/em, so `"4"` renders
at the 72 px/em the reference receipts rasterize at), or a `:background`
colour. A logifos SVG carries glyph outlines as paths and no text, so no font
input is needed; the caller's font bytes therefore do not travel to svgpng.
The conversion calls `require "svgpng"` on first use and is not usable inside
a non-main Ractor.

## Development and focused checks

```sh
bundle install
bundle exec rake compile
bundle exec rspec spec/render_spec.rb spec/logifos
bundle exec rubocop
```

`bundle exec rake compile` builds the MRI extension for the running Ruby and
needs a Rust toolchain. Set `LOGIFOS_LIBRARY_PATH` to the absolute path of a
matching native library to run the native cases, and `LOGIFOS_FONT` to an
OpenType MATH face for the end-to-end MathML render. Without them, those cases
are explicitly skipped and the unit checks still run. The native cases cover
negotiation, UTF-8 byte limits, binary font transport, bad input, typed
refusals, independent contexts and repeated allocation/free.

`spec/package_smoke_spec.rb` builds the source gem, installs it into temporary
storage and compiles the extension there, so it needs a Rust toolchain and is
left to continuous integration.

Bundler creates a local `Gemfile.lock`; it is not committed.

## Releases and migrations

0.1.0 is the first release; its changes are recorded in [HISTORY.txt](HISTORY.txt).
Platform gems come only from the cross-gem train (`gem-build.yml` on push and
`release.yml` by dispatch), which asserts that both engine tiers ride every
platform gem, builds with the release's dock image and cross ruby set
(`RUBY_CC_VERSION` 4.1.0/4.0.7/3.4.11/3.3.12/3.2.11), and installs the gem on
six platforms before publishing. The GNU Linux gems are built under their
libc-explicit platform names (`x86_64-linux-gnu`, `aarch64-linux-gnu`,
`arm-linux-gnu`) beside their `-linux-musl` siblings, so RubyGems on Alpine
resolves the musl gem rather than a glibc build. The published dock images
carry 4.1.0-preview1 only, so the train cross-builds the released Ruby 4.1.0
inside the container first (`.github/scripts/cross-ruby-4.1.0.sh`, the way
rake-compiler-dock's image build does, with the same three 4.1.0 cross-build
patches as rake-compiler-dock's own 4.1.0 update — PR #226, tracked in #222 —
whose musl fix types the statx file ids with `uint32_t`/`uint64_t`;
logifos-ruby#116), and the `smoke-ruby-41`
jobs install the Linux, macOS and Windows gems on the released 4.1 and load the
extension (the Windows legs through `smoke-ruby-41.ps1`). The Windows 4.1 gems
build with magnus 0.9.5 from crates.io, whose Ruby 4.1 Windows fix
("use rb_len_t for windows compatibility on Ruby 4.1", matsadler/magnus
b3a19f5d; logifos-ruby#117) supersedes the vendored 0.9.4 copy. The darwin 4.1 cross build
compiles rb-sys's two stable-API shims
itself (`ext/logifos_native/build.rs`: rb-sys-dock's `runas` resets the
container environment, so rb-sys's own shim object comes out of the host
compiler and ld64 ignores it). There
are no migrations: no earlier version was released.

## License

MIT; see [LICENSE.txt](LICENSE.txt).
