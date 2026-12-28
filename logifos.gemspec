# frozen_string_literal: true

require_relative "lib/logifos/version"

Gem::Specification.new do |spec|
  spec.name = "logifos"
  spec.version = Logifos::VERSION
  spec.platform = Gem::Platform::RUBY

  spec.authors = ["Ribose Inc."]
  spec.email = ["open.source@ribose.com"]

  spec.summary = "Math formula rendering through the bundled logifos engine."
  spec.description = <<~DESC
    Renders math formulas to deterministic SVG through the bundled
    logifos Rust engine: platform gems ship the native extension and the
    portable engine cdylib, syntax models transform into the central
    Formula model, which lays out to a box tree and emits SVG. An external
    engine can still be passed with library_path:.
  DESC
  spec.homepage = "https://github.com/logifos/logifos-ruby"
  spec.license = "MIT"

  spec.metadata = {
    "bug_tracker_uri" => "https://github.com/logifos/logifos-ruby/issues",
    "changelog_uri" => "https://github.com/logifos/logifos-ruby/blob/main/HISTORY.txt",
    "homepage_uri" => "https://github.com/logifos/logifos-ruby",
    "source_code_uri" => "https://github.com/logifos/logifos-ruby",
    "rubygems_mfa_required" => "true"
  }

  # Rust extension
  spec.extensions = ["ext/logifos_native/extconf.rb"]

  spec.files = Dir.glob("{lib,ext,vendor/moxml,vendor/magnus}/**/*") + %w[
    HISTORY.txt
    LICENSE.txt
    Rakefile
    README.md
    logifos.gemspec
    Cargo.toml
    Cargo.lock
  ]
  spec.files.reject! { |f| File.directory?(f) }
  # Cargo build trees are never gem content (a dirty local
  # ext/logifos_native/target once inflated a build to 218 MB).
  spec.files.reject! { |f| f.include?("/target/") || f.start_with?("target/") }
  # Binaries are never tracked in git, and the ruby (source) gem stays
  # slim: the pure-portable cdylib is vendored ONLY into platform gems
  # by the cross-gem build (rake gem:vendor_cdylib), never by a plain
  # `gem build`.
  spec.files.reject! do |f|
    f =~ /\.(dll|so|dylib|lib|bundle)\Z/ &&
      !(ENV["LOGIFOS_VENDOR_CDYLIB"] == "1" &&
        f =~ %r{\Alib/logifos/native/liblogifos\.(so|dylib|dll)\Z})
  end
  spec.require_paths = ["lib"]

  spec.required_ruby_version = ">= 3.2.0"

  # Required for Rust extension
  spec.add_dependency "rb_sys", "~> 0.9.39"
  # The ffi tier (MRI without the extension, TruffleRuby) binds the
  # vendored cdylib through these.
  spec.add_dependency "ffi", "~> 1.17"
  spec.add_dependency "json", "~> 2.6"
end
