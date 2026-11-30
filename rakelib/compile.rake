# frozen_string_literal: true

require "rb_sys/extensiontask"

gemspec = defined?(GEMSPEC) ? GEMSPEC : Gem::Specification.load("logifos.gemspec")

RbSys::ExtensionTask.new("logifos_cdylib", gemspec) do |ext|
  ext.lib_dir = "lib/logifos"
end
