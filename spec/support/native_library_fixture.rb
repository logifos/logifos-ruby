# frozen_string_literal: true

require "fileutils"
require "ffi"
require "json"
require "open3"
require "tempfile"
require "tmpdir"

# The stand-in engine of spec/logifos/native_library_spec.rb: the C ABI of
# logifos-ffi, compiled from spec/support/native_library_fixture when the
# spec suite first needs it. A spec selects the library's answers around an
# example through `control` and reads the calls the library received through
# `state`.
module NativeLibraryFixture
  class BuildError < StandardError; end

  SOURCE = File.expand_path("native_library_fixture", __dir__)
  LIBRARY = case RUBY_PLATFORM
            when /darwin/ then "liblogifos_fixture.dylib"
            when /mswin|mingw/ then "logifos_fixture.dll"
            else "liblogifos_fixture.so"
            end
  # Windows caps one environment variable at 32,767 characters, so a long
  # response sequence travels in a file instead (RESPONSES_FILE).
  ENVIRONMENT_LIMIT = 4096
  DEFAULTS = {
    "LOGIFOS_FIXTURE_ABI" => "1",
    "LOGIFOS_FIXTURE_SCHEMA" => "1",
    "LOGIFOS_FIXTURE_FEATURES" => "3",
    "LOGIFOS_FIXTURE_ENGINE_VERSION" => "9.0.0",
    "LOGIFOS_FIXTURE_STATUS" => "0",
    "LOGIFOS_FIXTURE_RESPONSE_HEX" => "",
    "LOGIFOS_FIXTURE_RESPONSES_HEX" => "",
    "LOGIFOS_FIXTURE_RESPONSES_FILE" => ""
  }.freeze

  class << self
    # The built library's absolute path.
    def path
      @path ||= build
    end

    # Answers the library gives inside the block (the defaults, overridden by
    # `answers`, e.g. `status: 2`, or `responses_hex: "a;b"` for one response
    # per call in sequence, the last repeating), with the recorded calls
    # zeroed first.
    def control(**answers)
      settings = DEFAULTS.merge(answers.transform_keys { |key| "LOGIFOS_FIXTURE_#{key.to_s.upcase}" })
      file = long_sequence_file(settings)
      with_environment(settings) do
        observation.logifos_fixture_reset
        yield
      end
    ensure
      file&.close!
    end

    # A long response sequence moves to a temporary file the fixture reads.
    def long_sequence_file(settings)
      hex = settings["LOGIFOS_FIXTURE_RESPONSES_HEX"].to_s
      return if hex.length <= ENVIRONMENT_LIMIT

      file = Tempfile.new(["logifos-fixture-responses", ".hex"])
      file.write(hex)
      file.flush
      file.close
      settings["LOGIFOS_FIXTURE_RESPONSES_HEX"] = ""
      settings["LOGIFOS_FIXTURE_RESPONSES_FILE"] = file.path
      file
    end

    # What the library received since `control` began.
    def state
      pointer = observation.logifos_fixture_state
      json = pointer.read_string
      observation.logifos_fixture_string_free(pointer)
      JSON.parse(json)
    end

    private

    def with_environment(settings)
      previous = settings.keys.to_h { |key| [key, ENV.fetch(key, nil)] }
      settings.each { |key, value| ENV[key] = value.to_s }
      yield
    ensure
      previous&.each { |key, value| ENV[key] = value }
    end

    def observation
      library = path
      @observation ||= Module.new do
        extend FFI::Library

        ffi_lib library
        attach_function :logifos_fixture_state, [], :pointer
        attach_function :logifos_fixture_string_free, [:pointer], :void
        attach_function :logifos_fixture_reset, [], :void
      end
    end

    def build
      target = Dir.mktmpdir("logifos-native-library-fixture")
      at_exit { remove_target(target) }
      command = ["cargo", "build", "--locked", "-j", "1", "--target-dir", target]
      _, error, status = Open3.capture3({ "CARGO_INCREMENTAL" => "0" }, *command, chdir: SOURCE)
      raise BuildError, error unless status.success?

      File.join(target, "debug", LIBRARY)
    end

    def remove_target(target)
      FileUtils.remove_entry(target)
    rescue SystemCallError
      nil
    end
  end
end
