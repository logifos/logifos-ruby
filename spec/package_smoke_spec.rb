# frozen_string_literal: true

require "digest"
require "fileutils"
require "logifos/version"
require "open3"
require "rbconfig"
require "rubygems/package"
require "tmpdir"

RSpec.describe "the installed gem" do
  PACKAGE_FILES = %w[
    HISTORY.txt LICENSE.txt README.md Rakefile logifos.gemspec Cargo.toml Cargo.lock
    lib/logifos.rb lib/logifos/batch.rb lib/logifos/config.rb lib/logifos/context.rb
    lib/logifos/errors.rb lib/logifos/native.rb lib/logifos/png.rb
    lib/logifos/native_library.rb lib/logifos/ractor_support.rb
    lib/logifos/native_runtime.rb lib/logifos/response.rb lib/logifos/results.rb
    lib/logifos/version.rb
    ext/logifos_native/Cargo.toml ext/logifos_native/build.rs ext/logifos_native/extconf.rb
    ext/logifos_native/src/lib.rs ext/logifos_native/src/stable_api_shims.c
    ext/logifos_cdylib/Cargo.toml ext/logifos_cdylib/src/lib.rs
    vendor/moxml/Cargo.toml
    vendor/moxml/src/bin/export_rows.rs vendor/moxml/src/document/error.rs
    vendor/moxml/src/document/mod.rs vendor/moxml/src/document/parse.rs
    vendor/moxml/src/document/write.rs vendor/moxml/src/entity_registry.rs
    vendor/moxml/src/lexical.rs vendor/moxml/src/lib.rs
    vendor/moxml/src/strict_admission.rs vendor/moxml/src/wasmface.rs
    vendor/moxml/src/wildcard.rs vendor/moxml/src/xsd_regex.rs
    vendor/magnus/CHANGELOG.md vendor/magnus/Cargo.toml vendor/magnus/LICENSE
    vendor/magnus/README.md vendor/magnus/build.rs
    vendor/magnus/src/api.rs vendor/magnus/src/block.rs vendor/magnus/src/class.rs
    vendor/magnus/src/debug.rs vendor/magnus/src/embed.rs vendor/magnus/src/encoding.rs
    vendor/magnus/src/enumerator.rs vendor/magnus/src/error.rs
    vendor/magnus/src/exception.rs vendor/magnus/src/fiber.rs vendor/magnus/src/float.rs
    vendor/magnus/src/gc.rs vendor/magnus/src/integer.rs vendor/magnus/src/into_value.rs
    vendor/magnus/src/io.rs vendor/magnus/src/lib.rs vendor/magnus/src/macros.rs
    vendor/magnus/src/method.rs vendor/magnus/src/module.rs vendor/magnus/src/mutex.rs
    vendor/magnus/src/numeric.rs vendor/magnus/src/object.rs vendor/magnus/src/process.rs
    vendor/magnus/src/r_array.rs vendor/magnus/src/r_bignum.rs
    vendor/magnus/src/r_complex.rs vendor/magnus/src/r_file.rs
    vendor/magnus/src/r_float.rs vendor/magnus/src/r_hash.rs vendor/magnus/src/r_match.rs
    vendor/magnus/src/r_object.rs vendor/magnus/src/r_rational.rs
    vendor/magnus/src/r_regexp.rs vendor/magnus/src/r_string.rs
    vendor/magnus/src/r_struct.rs vendor/magnus/src/r_typed_data.rs
    vendor/magnus/src/range.rs vendor/magnus/src/rb_sys.rs
    vendor/magnus/src/scan_args.rs vendor/magnus/src/symbol.rs
    vendor/magnus/src/thread.rs vendor/magnus/src/time.rs
    vendor/magnus/src/try_convert.rs vendor/magnus/src/typed_data.rs
    vendor/magnus/src/value.rs vendor/magnus/src/value/flonum.rs
  ].freeze
  LICENSE_SHA256 =
    "2d0f8a412f45f64d0e2bba4f9592907371613f219fe01f2e7a88c0381a672d07"

  def run_ruby(*arguments, directory:, gem_home:)
    environment = {
      "PATH" => ENV.fetch("PATH"),
      "TMPDIR" => @scratch,
      "GEM_HOME" => gem_home,
      "GEM_PATH" => ([gem_home] + Gem.path).join(File::PATH_SEPARATOR),
      "LOGIFOS_LIBRARY_PATH" => ENV.fetch("LOGIFOS_LIBRARY_PATH", nil)
    }
    # Windows's RubyGems computes its config path from the profile
    # variables; the stripped environment must carry them.
    %w[HOME USERPROFILE HOMEDRIVE HOMEPATH APPDATA].each do |key|
      value = ENV.fetch(key, nil)
      environment[key] = value if value
    end
    output, error, status = Open3.capture3(
      environment, RbConfig.ruby, *arguments,
      chdir: directory, unsetenv_others: true
    )
    raise "Ruby command failed (#{status.exitstatus}): #{output}#{error}" unless status.success?

    output
  end

  before(:context) do
    # Windows's RubyGems 4.x dies at startup in a stripped child
    # environment (config_file.rb joins a nil sysconfdir — the #8 profile
    # seeding cannot fix a rubygems-internal nil), so the child-spawn
    # smoke runs where RubyGems's own config loading survives; darwin and
    # linux cover the package contract until rubygems carries the guard.
    skip "Windows child environments cannot load RubyGems config" if Gem.win_platform?

    @checkout = File.expand_path("..", __dir__)
    @scratch = Dir.mktmpdir("logifos-package-", ENV.fetch("TMPDIR", Dir.tmpdir))
    @gem_home = File.join(@scratch, "gems")
    @consumer = File.join(@scratch, "consumer")
    @artifact = File.join(@scratch, "logifos.gem")
    FileUtils.mkdir_p([@gem_home, @consumer])
    raise "consumer directory must be outside the checkout" if @consumer.start_with?("#{@checkout}/")

    gem_command = File.join(RbConfig::CONFIG.fetch("bindir"), "gem")
    run_ruby(gem_command, "build", "logifos.gemspec", "--output", @artifact,
             directory: @checkout, gem_home: @gem_home)
    run_ruby(gem_command, "install", "--local", @artifact, "--no-document",
             "--install-dir", @gem_home, "--ignore-dependencies",
             directory: @consumer, gem_home: @gem_home)
    @package = Gem::Package.new(@artifact)
    @specification = @package.spec
    @installed = File.join(@gem_home, "gems", @specification.full_name)
  end

  after(:context) do
    FileUtils.remove_entry(@scratch) if @scratch && File.directory?(@scratch)
  end

  it "ships exactly the public Ruby files and notices" do
    expect(@package.contents.sort).to eq(PACKAGE_FILES.sort)
  end

  it "retains the package identity, Ruby minimum and bundled engine boundary" do
    expect(@specification.name).to eq("logifos")
    expect(@specification.version.to_s).to eq(Logifos::VERSION)
    expect(@specification.required_ruby_version.to_s).to eq(">= 3.2.0")
    expect(@specification.licenses).to eq(["MIT"])
    expect(@specification.extensions).to eq(["ext/logifos_native/extconf.rb"])
    expect(@specification.runtime_dependencies.map(&:name).sort).to eq(%w[ffi json rb_sys])
  end

  it "installs the unchanged MIT notice" do
    expect(Digest::SHA256.file(File.join(@installed, "LICENSE.txt")).hexdigest)
      .to eq(LICENSE_SHA256)
  end

  it "loads by gem name outside the checkout with the packaged version" do
    output = run_ruby("-e", <<~'RUBY', directory: @consumer, gem_home: @gem_home)
      require "logifos"
      specification = Gem.loaded_specs.fetch("logifos")
      expected = File.join(ENV.fetch("GEM_HOME"), "gems", specification.full_name)
      # macOS symlinks /var to /private/var; compare the real paths.
      abort "loaded #{specification.full_gem_path}, expected #{expected}" unless File.realpath(specification.full_gem_path) == File.realpath(expected)
      loaded = $LOADED_FEATURES.find { |path| path.end_with?("/lib/logifos.rb") }
      abort "loaded source outside the installed gem" unless loaded && File.realpath(loaded) == File.realpath(File.join(expected, "lib/logifos.rb"))
      abort "version mismatch" unless Logifos::VERSION == specification.version.to_s
      puts Logifos::VERSION
    RUBY
    expect(output.strip).to eq(Logifos::VERSION)
  end

  it "refuses typed from the installed gem without a usable engine" do
    # The sandbox install skips dependency resolution, so the engine ext
    # does not build there: the gem must still refuse typed — either the
    # missing-engine LibraryError or the engine's own typed code.
    output = run_ruby("-e", <<~'RUBY', directory: @consumer, gem_home: @gem_home)
      require "logifos"
      begin
        Logifos.render({}, formula_contract: {})
      rescue Logifos::EngineError => error
        abort "unclassified refusal" if error.code.to_s.empty?
        puts "typed refusal: #{error.code}"
      rescue Logifos::LibraryError => error
        abort "unexpected message" unless error.message.include?("no bundled engine")
        puts "typed refusal: no engine"
      else
        abort "unexpected render"
      end
    RUBY
    expect(output.strip).to start_with("typed refusal:")
  end

  it "runs native transport cases from the installed gem outside the checkout" do
    skip "set LOGIFOS_LIBRARY_PATH to a matching native library" unless ENV.fetch("LOGIFOS_LIBRARY_PATH", nil)
    output = run_ruby("-rrspec/core", "-e", "exit RSpec::Core::Runner.run(ARGV)",
                      File.join(@checkout, "spec/logifos/native_runtime_spec.rb"),
                      directory: @consumer, gem_home: @gem_home)
    expect(output).to include("21 examples, 0 failures")
  end
end
