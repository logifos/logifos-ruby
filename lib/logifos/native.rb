# frozen_string_literal: true

module Logifos
  # The MRI tier: the platform gem's compiled extension defines the
  # transport queries and `request_v1` below through magnus (logifos-rs's
  # logifos-ffi `ruby` feature); this Ruby module only reports availability
  # and triggers the lazy load. The ffi-gem cdylib tier (NativeLibrary)
  # serves when the extension is absent.
  module Native
    @native_state = :pending

    class << self
      # First call performs the lazy bundle load: binding the statically
      # linked engine costs on startup, and `require "logifos"` must stay
      # cheap for consumers that only configure up front.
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
        # A non-main Ractor may not set module instance variables, so only
        # the main Ractor fills the cache.
        @native_state = loaded if Ractor.current == Ractor.main
        loaded
      end

      # rake-compiler installs the extension under the running Ruby's
      # version directory; a source install puts it on the load path flat.
      def load_extension
        require_extension
      rescue Ractor::IsolationError
        # Ruby 3.2 and 3.3 wrap `require` in rubygems' activation monitor,
        # which a non-main Ractor may not touch; rubygems keeps the original
        # as `gem_original_require`, and the ractor-safe extension (it
        # defines no constants) loads through it.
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
