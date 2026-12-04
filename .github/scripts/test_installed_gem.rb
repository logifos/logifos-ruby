# frozen_string_literal: true

# The installed-gem smoke (the release train's per-platform job): the
# bundled engine loads without any library_path, the ABI negotiates, a
# parse round-trips, and a fontless render refuses typed — fonts stay
# caller-side, so the render gate is the refusal, not an SVG.

require "logifos"

runtime = Logifos::NativeRuntime.new
abort "smoke: the engine version is missing" if runtime.library.engine_version.to_s.empty?

capabilities = runtime.negotiate
abort "smoke: negotiate did not advertise the parse op" unless capabilities["implemented_operations"].include?("parse")
abort "smoke: negotiate did not advertise the render op" unless capabilities["implemented_operations"].include?("render")

# The explicit v1 wire request for a MathML parse; every request carries
# its options.
parsed = runtime.request(
  abi_version: 1, schema_version: 1, op: "parse", options: {},
  format: "mathml", source: "<math><mi>x</mi><mo>+</mo><mn>1</mn></math>"
)
model = parsed.fetch("model")
abort "smoke: the parse produced no model" unless model.is_a?(Hash) && !model.empty?

begin
  runtime.render(model, formula_contract: parsed.fetch("formula_contract"), format: :svg, options: {})
  abort "smoke: a fontless render must refuse, not emit"
rescue Logifos::EngineError => e
  abort "smoke: unexpected refusal code #{e.code}" unless %w[MISSING_FONT INVALID_REQUEST].include?(e.code)
end

puts "logifos smoke: engine #{runtime.library.engine_version} loaded, parsed, gated"
