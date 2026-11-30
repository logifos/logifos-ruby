# frozen_string_literal: true

# The x64-mingw32 platform stub: Ruby >= 3.2 (our floor) never shipped
# a legacy-MinGW build — the newest x64-mingw32 Ruby is 3.0, which
# cannot run logifos at all — so a native x64-mingw32 gem is
# unbuildable. This lib-only platform gem installs cleanly and
# requires an explicit library_path, completing the platform matrix
# for resolvers without pretending to carry an engine.

require "fileutils"

version = File.read("lib/logifos/version.rb")[/VERSION = "([^"]+)"/, 1]
abort "cannot read the gem version" unless version

FileUtils.rm_rf("stub")
FileUtils.mkdir_p("stub/lib/logifos")
FileUtils.cp_r(Dir.glob("lib/logifos/*.rb"), "stub/lib/logifos/")

gemspec = <<~SPEC
  # frozen_string_literal: true

  Gem::Specification.new do |spec|
    spec.name = "logifos"
    spec.version = "#{version}.universal.x64-mingw32"
    spec.authors = ["Ribose Inc."]
    spec.email = ["open.source@ribose.com"]
    spec.summary = "Math formula rendering through the logifos engine (platform stub)."
    spec.description = "Legacy-MinGW platform stub: no engine ships for this platform; pass library_path: explicitly."
    spec.homepage = "https://github.com/logifos/logifos-ruby"
    spec.license = "MIT"
    spec.platform = "x64-mingw32"
    spec.required_ruby_version = Gem::Requirement.new(">= 3.2.0")
    spec.files = Dir.glob("lib/logifos/*.rb")
    spec.require_paths = ["lib"]
    spec.add_dependency "ffi", "~> 1.17"
    spec.add_dependency "json", "~> 2.6"
    spec.metadata["rubygems_mfa_required"] = "true"
  end
SPEC
File.write("stub/logifos.gemspec", gemspec)

FileUtils.chdir("stub") do
  system("gem", "build", "logifos.gemspec") || abort("stub gem build failed")
end
