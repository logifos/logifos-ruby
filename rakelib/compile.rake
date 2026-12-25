# frozen_string_literal: true

require "rb_sys/extensiontask"
require "rb_sys/toolchain_info"

# Load gemspec directly if GEMSPEC constant is not defined
gemspec = defined?(GEMSPEC) ? GEMSPEC : Gem::Specification.load("logifos.gemspec")

RbSys::ExtensionTask.new("logifos_native", gemspec) do |ext|
  ext.lib_dir = "lib/logifos"

  # Vendor the pure-portable cdylib into platform gems (TODO.perf/9).
  # Runs inside the rake process at platform-spec finalization: derive
  # the triple from rb_sys's own platform table, build, and declare the
  # file — rake-compiler stages callback-added files from the tree
  # (define_staging_file_tasks). No workflow env or shell splicing.
  ext.cross_compiling do |spec|
    next if spec.platform == Gem::Platform::RUBY

    plat = spec.platform.to_s
    # parsanol-ruby#710: the glibc Linux platforms are named -linux-gnu;
    # rb_sys's table keeps the bare -linux keys (the -gnu names are
    # aliases), and arm has no alias entry.
    alias_data = RbSys::ToolchainInfo::DATA.values.find { |data| Array(data["aliases"]).include?(plat) }
    data = RbSys::ToolchainInfo::DATA[plat] || alias_data
    triple = if data
               data.fetch("rust-target")
             else
               { "arm-linux-gnu" => "arm-unknown-linux-gnueabihf",
                 "arm-linux-musl" => "arm-unknown-linux-musleabihf" }.fetch(plat)
             end

    sh "cargo", "build", "--release", "-p", "logifos_cdylib", "--target", triple
    art = Dir["target/#{triple}/release/liblogifos.{so,dylib,dll}",
              "target/#{triple}/release/logifos.dll"].first
    raise "cdylib artifact not found for #{plat} (#{triple})" unless art

    # rake-compiler derives required_ruby_version from the built Ruby set
    # ("< 4.1.dev" when 4.0 is the newest binary), which refuses every newer
    # Ruby outright (parsanol-ruby#701/#704): keep the gemspec's own floor —
    # a Ruby past the built binaries runs the ffi cdylib tier.
    spec.required_ruby_version = gemspec.required_ruby_version

    # rake-compiler stages callback-added files FROM the project tree —
    # the source file must exist there when the staging task runs. The MRI
    # tier is the single file lib/logifos/native.rb, so unlike parsanol-ruby,
    # whose native/ is a source directory, this directory exists only once
    # the vendoring creates it.
    mkdir_p "lib/logifos/native"
    cp art, "lib/logifos/native/"
    spec.files << "lib/logifos/native/#{File.basename(art)}"
  end
end
