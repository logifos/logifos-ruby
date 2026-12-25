# frozen_string_literal: true

require "ffi"
require_relative "errors"
require_relative "native"

module Logifos
  # The ABI's owned, length-delimited response. Only its allocator may free it.
  class NativeBuffer < FFI::Struct
    layout :ptr, :pointer, :len, :size_t
  end

  # One loaded engine serves a runtime: the MRI extension's Logifos::Native
  # when the platform gem or a source install compiled it (no library_path),
  # else the ffi-gem cdylib tier bound by path. Each tier owns the allocation
  # and free function for its calls.
  class NativeLibrary
    QUERY_TYPES = { abi_version: :uint32, schema_version: :uint32, features: :uint64, engine_version: :string }.freeze
    # The transport's refusal of its arguments; the extension tier reports
    # it as a nil response.
    INVALID_REQUEST = 1
    VENDORED = %w[liblogifos.dylib liblogifos.so logifos.dll].freeze

    attr_reader :library_path, :abi_version, :schema_version, :engine_version, :features

    # An explicit library_path must name a readable library by absolute path;
    # a located one is this gem's own search result and is trusted.
    def initialize(required_features:, library_path: nil, located: false)
      @library_path = library_path&.dup&.freeze
      validate_path(library_path) if library_path && !located
      @api = bind_library if library_path
      @abi_version, @schema_version, @engine_version, @features = queries
      check_compatibility(required_features)
    rescue LoadError, FFI::NotFoundError => e
      raise LibraryError, "cannot load requested native library: #{e.message}"
    end

    # Search order: explicit override, gem-vendored cdylib next to the gem's
    # lib (lib/logifos/native, where the cross-gem build puts it), then the
    # system linker path — the parsanol-ruby ffi tier's order.
    def self.locate_library(lib = File.expand_path("..", __dir__))
      candidates(lib).find { |candidate| File.file?(candidate) || loadable?(candidate) }
    end

    def self.candidates(lib)
      override = ENV.fetch("LOGIFOS_FFI_LIB", nil)
      override = nil if override && override.empty?
      vendored = VENDORED.filter_map do |name|
        path = File.expand_path(name, File.join(lib, "logifos", "native"))
        path if File.file?(path)
      end
      [override, *vendored, "logifos"].compact
    end

    def self.loadable?(candidate)
      FFI::DynamicLibrary.open(candidate, FFI::DynamicLibrary::RTLD_NOW)
      true
    rescue LoadError, StandardError
      false
    end

    def exchange(bytes)
      raise ArgumentError, "request bytes must be a String" unless bytes.is_a?(String)

      bytes = bytes.b
      input = nil
      return request_through_extension(bytes) unless @api

      input = FFI::MemoryPointer.new(:uint8, [bytes.bytesize, 1].max)
      input.put_bytes(0, bytes)
      exchange_buffer(input, bytes.bytesize)
    ensure
      input&.free
    end

    private

    def queries
      if @api
        [@api[:abi_version].call, @api[:schema_version].call, @api[:engine_version].call.dup.freeze,
         @api[:features].call]
      else
        [Native.abi_version, Native.schema_version, Native.engine_version.dup.freeze, Native.features]
      end
    end

    def request_through_extension(bytes)
      response = Native.request_v1(bytes)
      raise TransportError, INVALID_REQUEST unless response

      response.dup.force_encoding(Encoding::UTF_8)
    end

    def validate_path(path)
      return if path.is_a?(String) && File.absolute_path(path) == path && File.file?(path) && File.readable?(path)

      raise LibraryError, "library_path must name a readable library by absolute path"
    end

    # The entry points as FFI::Function values, not a module extended with
    # FFI::Library: binding a module sets module instance variables, which a
    # non-main Ractor may not do (Ractor::IsolationError).
    def bind_library
      library = FFI::DynamicLibrary.open(library_path, FFI::DynamicLibrary::RTLD_NOW)
      bindings = QUERY_TYPES.to_h do |name, type|
        [name, FFI::Function.new(type, [], library.find_function("logifos_#{name}"))]
      end
      bindings.merge(
        request_v1: FFI::Function.new(:uint32, %i[pointer size_t pointer],
                                      library.find_function("logifos_request_v1")),
        buffer_free_v1: FFI::Function.new(:void, [FFI::StructByValue.new(NativeBuffer)],
                                          library.find_function("logifos_buffer_free_v1"))
      )
    end

    def check_compatibility(required)
      raise CompatibilityError, "unsupported ABI version: #{abi_version}" unless abi_version == 1
      raise CompatibilityError, "unsupported schema version: #{schema_version}" unless schema_version == 1
      return if features & required == required

      raise CompatibilityError, "native library lacks required features: #{required}"
    end

    def release(buffer)
      @api[:buffer_free_v1].call(buffer)
      buffer[:ptr] = FFI::Pointer.new(0)
      buffer[:len] = 0
    end

    def exchange_buffer(input, length)
      buffer = NativeBuffer.new
      begin
        status = @api[:request_v1].call(input, length, buffer)
        raise TransportError, status unless status.zero?
        raise ProtocolError, "native library returned a null response" if buffer[:ptr].null?

        buffer[:ptr].read_string(buffer[:len]).force_encoding(Encoding::UTF_8)
      ensure
        release(buffer)
      end
    end
  end
end
