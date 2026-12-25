# frozen_string_literal: true

require_relative "ractor_support"

module Logifos
  # The MRI tier: the platform gem's compiled extension defines the
  # transport queries and `request_v1` below through magnus (logifos-rs's
  # logifos-ffi `ruby` feature); this Ruby module only reports availability
  # and triggers the lazy load. The ffi-gem cdylib tier (NativeLibrary)
  # serves when the extension is absent.
  #
  # The loaded extension is global read-only content: once loaded, every
  # Ractor reads the same state and calls the same module functions. The
  # state is resolved once on the main Ractor (below), so a worker never
  # loads it and never writes a module instance variable; a runtime's
  # library handle is context state and stays in that Ractor.
  module Native
    @native_state = :pending

    class << self
      # First call performs the lazy bundle load when the main Ractor has not
      # resolved it yet: binding the statically linked engine costs on
      # startup, and `require "logifos"` must stay cheap for consumers that
      # only configure up front.
      def available?
        native_load!
        extension_loaded?
      end

      def extension_loaded?
        native_load! == :loaded
      end

      private

      def native_load!
        state = @native_state
        return state unless state == :pending

        loaded = load_extension
        # A non-main Ractor may not set module instance variables; the state
        # is a symbol (Ractor-shareable), so a worker only reports it.
        @native_state = loaded if RactorSupport.main_ractor?
        loaded
      end

      # Ruby 3.2 and 3.3 refuse `require` in a non-main Ractor: rubygems'
      # activation monitor, and under Bundler Ruby 3.3's bundled_gems patch
      # (a define_method block) raise. Rubygems keeps the original as
      # `gem_original_require`, and the ractor-safe extension (it defines no
      # constants) loads through it.
      def load_extension
        require_extension
      rescue Ractor::IsolationError
        original_require_extension
      rescue RuntimeError => e
        raise unless e.message.include?("different Ractor")

        original_require_extension
      end

      def original_require_extension
        return :unavailable unless respond_to?(:gem_original_require, true)

        load_through_original_require
      end

      def require_extension
        native_paths.each do |path|
          require path
          return :loaded
        rescue LoadError
          next
        end
        :unavailable
      end

      def load_through_original_require
        native_paths.each do |path|
          gem_original_require(path)
          return :loaded
        rescue LoadError
          next
        end
        :unavailable
      end

      def native_paths
        ["logifos/#{RUBY_VERSION.split(".").take(2).join(".")}/logifos_native",
         "logifos/logifos_native"]
      end
    end
  end
end

# Resolve the extension on the main Ractor when logifos/native is loaded
# there: requiring a native extension from a non-main Ractor is an
# IsolationError on older Rubies, so a worker only observes the resolved
# state.
Logifos::Native.available? if Logifos::RactorSupport.main_ractor?
