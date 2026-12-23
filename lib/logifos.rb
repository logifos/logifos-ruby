# frozen_string_literal: true

require_relative "logifos/version"
require_relative "logifos/ractor_support"
require_relative "logifos/config"
require_relative "logifos/errors"
require_relative "logifos/results"
require_relative "logifos/native"
require_relative "logifos/native_runtime"

# The bootstrap module documents its render boundary at the method.
module Logifos
  # Renders through the bundled engine; library_path still selects an
  # external engine explicitly. config carries a render configuration (a
  # Logifos::Config, a Hash, or the path to a YAML file) into the request's
  # design block.
  # rubocop:disable-next Metrics/ParameterLists
  def self.render(formula_model, formula_contract:, library_path: nil, format: :svg, options: {}, config: nil)
    NativeRuntime.new(library_path: library_path).render(
      formula_model, formula_contract: formula_contract, format: format,
                     options: Config.resolve(options, config)
    )
  end
end
