# frozen_string_literal: true

require "rake"
require_relative "lib/logifos/version"

Gem::Specification.new do |spec|
  spec.name = "logifos"
  spec.version = Logifos::VERSION
  spec.authors = ["Ribose Inc."]
  spec.email = ["open.source@ribose.com"]
  spec.summary = "Math formula rendering through the bundled logifos engine."
  spec.description = <<~DESC
    Renders math formulas to deterministic SVG through the bundled
    logifos Rust engine: the platform gem vendors the engine cdylib per
    platform, syntax models transform into the central Formula model,
    which lays out to a box tree and emits SVG. An external engine can
    still be passed with library_path:.
  DESC
  spec.homepage = "https://github.com/logifos/logifos-ruby"
  spec.license = "MIT"
  spec.required_ruby_version = Gem::Requirement.new(">= 3.2.0")
  spec.extensions = ["ext/logifos_cdylib/extconf.rb"]
  spec.files = %w[
    HISTORY.txt
    LICENSE.txt
    README.md
    lib/logifos.rb
    lib/logifos/errors.rb
    lib/logifos/native_library.rb
    lib/logifos/native_runtime.rb
    lib/logifos/response.rb
    lib/logifos/version.rb
  ] + Dir.glob("ext/logifos_cdylib/**/*").reject do |f|
    File.directory?(f) || f.include?("/target/")
  end + FileList["lib/logifos/*.{bundle,so,dylib,dll}"]
  # The cross-gem train packs from spec.files: the docked `make install`
  # lands the compiled engine in lib/logifos/ BEFORE the stage copy — but
  # only if the artifact is named, and named LATE. A Dir.glob evaluates
  # at gemspec load, pre-compile, and is always empty (the first live
  # run, 46839097949, shipped six artifact-less gems every smoke
  # refused); rake's FileList resolves when the stage task runs,
  # post-compile. The source gem builds the ext at install time and the
  # list is empty there; the mingw32 stub is intentionally engine-free.
  spec.require_paths = ["lib"]
  # Source-gem installs build the engine ext at install time; rb_sys
  # is the build system that runs then.
  spec.add_dependency "ffi", "~> 1.17"
  spec.add_dependency "json", "~> 2.6"
  spec.add_dependency "rb_sys", "~> 0.9"
  spec.metadata["rubygems_mfa_required"] = "true"
end
