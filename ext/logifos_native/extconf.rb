# frozen_string_literal: true

# The Rust extension targets the CRuby C API through rb_sys/magnus. On
# engines whose C-extension story cannot build it (TruffleRuby compiles C
# extensions through Sulong and cannot load magnus-produced cdylibs; JRuby
# has no C-extension support), or when the pure-Ruby backend is requested
# explicitly, emit a no-op Makefile so the ruby-platform gem installs
# cleanly. Logifos::Native already falls back to the pure-Ruby parser at
# runtime (lib/logifos/native.rb rescues LoadError), so skipping the
# build here is sufficient — see
# https://github.com/logifos/logifos-ruby/issues/23
if ENV["LOGIFOS_PURE_RUBY"] == "1" || ENV["LOGIFOS_NATIVE"] == "0" ||
   RUBY_ENGINE != "ruby"
  # No mkmf yet (and not wanted on engines without a C toolchain): the
  # hand-written no-op Makefile is the whole contract.
  File.write("Makefile", <<~MAKEFILE)
    all:
    install:
    clean:
  MAKEFILE
  warn "logifos: skipping the Rust extension on #{RUBY_ENGINE} " \
       "(pure-Ruby backend will be used)"
  exit 0
end

require "mkmf"
require "rb_sys/mkmf"

create_rust_makefile("logifos/logifos_native") do |r|
  # Create debug builds in dev, release in production
  r.profile = ENV.fetch("RB_SYS_CARGO_PROFILE", :dev).to_sym

  # Persist RubyInstaller's headers into Make's later Cargo subprocess.
  if RUBY_PLATFORM.include?("mingw") && ENV.key?("RI_DEVKIT") && ENV.key?("MSYSTEM_PREFIX")
    sysroot = ENV.fetch("RI_DEVKIT").tr("\\", "/") + ENV.fetch("MSYSTEM_PREFIX")
    r.env["BINDGEN_EXTRA_CLANG_ARGS"] = ENV.fetch("BINDGEN_EXTRA_CLANG_ARGS") do
      "--target=x86_64-pc-windows-gnu --sysroot=#{sysroot} " \
        "-D__AVX512VLFP16INTRIN_H -D__AVX512FP16INTRIN_H"
    end
  end

  # rb-sys-build compiles its compiled stable API (the fallback for a Ruby
  # without a Rust impl, 4.1 at rb-sys 0.9) with CC_<rust target> and
  # AR_<rust target>. The rbsys darwin images name those only in the image
  # environment, which rb-sys-dock's `runas` sudo resets, so the archive falls
  # to the host GNU ar — a format ld64 rejects — and the shims stay undefined
  # in the darwin extension (logifos-ruby#116). Name the osxcross wrappers for
  # Make's Cargo subprocess.
  if (rust_target = ENV.fetch("RUST_TARGET", nil))&.end_with?("-apple-darwin")
    slug = rust_target.tr("-", "_")
    { "CC" => "#{rust_target}-clang", "AR" => "#{rust_target}-ar" }.each do |tool, wrapper|
      next if ENV.key?("#{tool}_#{slug}") || !system("command -v #{wrapper} >/dev/null 2>&1")

      r.env["#{tool}_#{slug}"] = wrapper
    end
  end

  # cargo rustc builds dependency cdylibs verbatim, and logifos ships
  # a cdylib crate-type (the ffi tier). On macOS every dylib in the
  # build resolves ruby symbols from the host process at load time, so
  # every link must tolerate undefined symbols. (extconf runs as a
  # subprocess, so this must be baked into the Makefile — env changes
  # here would not survive it.)
  r.extra_rustflags = %w[-C link-arg=-Wl,-undefined,dynamic_lookup] if RbConfig::CONFIG["host_os"].include?("darwin")

  # Enable stable API compiled fallback for ruby-head and older Ruby versions
  r.use_stable_api_compiled_fallback = true

  # Force install rust toolchain if needed (can also set RB_SYS_FORCE_INSTALL_RUST_TOOLCHAIN=true)
  r.force_install_rust_toolchain = false
end
