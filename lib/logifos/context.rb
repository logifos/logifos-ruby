# frozen_string_literal: true

require "forwardable"
require_relative "native_runtime"

module Logifos
  # The operating state of one logifos runtime: the engine handle (a
  # NativeRuntime, which binds its own library) and the options it was built
  # with. A Context is complete on its own and can be created inside any
  # Ractor. Logifos.context keeps the default one per Ractor; the
  # module-level API delegates to it. Nothing is shared between contexts.
  class Context
    extend Forwardable

    attr_reader :runtime, :library_path, :required_features

    def_delegators :runtime, :request, :request_bytes, :negotiate, :parse, :parse_latex,
                   :render, :render_mathml, :render_latex, :batch, :render_many

    # library_path selects an external engine explicitly (absolute path);
    # otherwise the MRI extension serves when it loaded, else the vendored
    # cdylib. required_features demands extra feature bits
    # (NativeRuntime::RENDER).
    def initialize(library_path: nil,
                   required_features: NativeRuntime::BUFFER_V1 | NativeRuntime::JSON_V1)
      @library_path = library_path
      @required_features = required_features
      @runtime = NativeRuntime.new(library_path: library_path, required_features: required_features)
      freeze
    end

    # The engine library this context bound.
    def library
      runtime.library
    end
  end
end
