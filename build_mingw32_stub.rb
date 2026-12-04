# frozen_string_literal: true

# The x64-mingw32 platform stub: Ruby >= 3.2 (the floor) never shipped a
# legacy-MinGW build, so a native gem is unbuildable there. This lib-only
# platform gem (the parsanol-ruby stub pattern) installs cleanly and
# requires an explicit library_path, completing the platform matrix for
# resolvers without pretending to carry an engine.
require "rubygems/package"

spec = Gem::Specification.load("logifos.gemspec")
spec.platform = Gem::Platform.new("x64-mingw32")
spec.extensions = []
spec.files = spec.files.reject { |f| f.start_with?("ext/") }
Gem::Package.build(spec)
