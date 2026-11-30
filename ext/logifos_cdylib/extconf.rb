# frozen_string_literal: true

# The gem's only extension is the engine itself: the vendored cdylib
# twin of logifos-rs's logifos-ffi, compiled per platform by the
# cross-gem matrix (and at install time from the source gem). Fiddle
# loads the artifact directly — no magnus, no Ruby C API. Engines
# without a C toolchain story skip the build; the gem then needs an
# explicit library_path (Logifos::NativeLibrary raises otherwise).
if RUBY_ENGINE != "ruby"
  File.write("Makefile", <<~MAKEFILE)
    all:
    install:
    clean:
  MAKEFILE
  warn "logifos: skipping the engine build on #{RUBY_ENGINE}; " \
       "pass library_path: explicitly to use an external engine"
  exit 0
end

require "mkmf"
require "rb_sys/mkmf"

create_rust_makefile("logifos_cdylib") do |r|
  r.profile = ENV.fetch("RB_SYS_CARGO_PROFILE", :dev).to_sym
end
