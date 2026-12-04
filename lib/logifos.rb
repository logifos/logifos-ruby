# frozen_string_literal: true

require_relative "logifos/version"
require_relative "logifos/errors"
require_relative "logifos/native"
require_relative "logifos/native_runtime"

# The bootstrap module documents its render boundary at the method.
module Logifos
  # Renders through the bundled engine; library_path still selects an
  # external engine explicitly.
  def self.render(formula_model, formula_contract:, library_path: nil, format: :svg, options: {})
    NativeRuntime.new(library_path: library_path).render(
      formula_model, formula_contract: formula_contract, format: format, options: options
    )
  end
end
