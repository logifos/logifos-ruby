# logifos-ruby

logifos-ruby connects Ruby to the bundled logifos Rust engine. Native
transport, negotiation, MathML parsing and SVG rendering with the fonts of
each call work through it; PNG output remains unavailable.

## Bundled engine

The engine ships the way parsanol-ruby's does, in two tiers. Platform gems
carry the MRI extension (`lib/logifos/<ruby version>/logifos_native`), which
binds the engine through magnus and hands Ruby the response bytes directly,
and the portable engine cdylib (`lib/logifos/native/liblogifos`), which the
ffi-gem tier loads when the extension is absent (TruffleRuby, an MRI whose
extension did not build). The source gem compiles the extension on install.
`Logifos::NativeRuntime.new` picks the extension when it loaded and the cdylib
otherwise, so a plain install works with no setup:

```ruby
require "logifos"

runtime = Logifos::NativeRuntime.new
capabilities = runtime.negotiate
puts capabilities.fetch("implemented_operations")
puts runtime.library.engine_version
```

The extension is declared Ractor-safe: a request hands Ruby its response
bytes and retains nothing between calls.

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
`result` hash on success. Responses are copied using their exact lengths and
freed once through the library that allocated them, before Ruby decodes JSON.
No native buffer escapes to the caller.

## Rendering and per-call fonts

`runtime.render(formula, formula_contract:, format: :svg, options: {})` sends a
render request to the same core and returns the result hash, which holds the
`svg` document. The contract identity must come from a parse the caller made
or from the caller's pinned Formula schema; the wrapper does not invent one. A
render without fonts refuses typed with `MISSING_FONT` at `/options/fonts`, and
PNG refuses with `UNSUPPORTED_OUTPUT`.

`runtime.render_mathml(mathml, fonts:, format: :svg, options: {})` parses a
MathML document and renders the model under the contract the parse returned,
so the model and the contract always agree. Invalid MathML raises
`Logifos::EngineError` (`INVALID_SOURCE`; `TRANSFORM_FAILED` when the syntax
parses but does not transform):

```ruby
fonts = [Logifos::NativeRuntime.font(id: "stix", bytes: File.binread(font_path))]
result = runtime.render_mathml("<math><mi>x</mi></math>", fonts: fonts)
puts result.fetch("svg")
```

`Logifos.render` accepts the render arguments plus `library_path:` for an
external engine. Retain a `NativeRuntime` for repeated calls.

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
platform gem and installs the gem on six platforms before publishing. There
are no migrations: no earlier version was released.

## License

MIT; see [LICENSE.txt](LICENSE.txt).
