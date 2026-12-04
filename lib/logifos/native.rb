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
        return @native_state unless @native_state == :pending

        @native_state = load_extension
      end

      # rake-compiler installs the extension under the running Ruby's
      # version directory; a source install puts it on the load path flat.
      def load_extension
        require "logifos/#{RUBY_VERSION.split(".").take(2).join(".")}/logifos_native"
        :loaded
      rescue LoadError
        begin
          require "logifos/logifos_native"
          :loaded
        rescue LoadError
          :unavailable
        end
      end
    end
  end
end
