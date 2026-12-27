# frozen_string_literal: true

# The installed-gem smoke (the release train's per-platform job): the
# bundled engine loads without any library_path, the ABI negotiates, a
# parse round-trips, and a fontless render refuses typed — fonts stay
# caller-side, so the render gate is the refusal, not an SVG. When
# LOGIFOS_FONT names a math face, the smoke also renders and checks the
# render receipt against the document, the engine, the face and the parse's
# contract identity (rs#267).

require "logifos"

runtime = Logifos::NativeRuntime.new
abort "smoke: the engine version is missing" if runtime.library.engine_version.to_s.empty?

capabilities = runtime.negotiate
abort "smoke: negotiate did not advertise the parse op" unless capabilities.implemented_operations.include?("parse")
abort "smoke: negotiate did not advertise the render op" unless capabilities.implemented_operations.include?("render")

parsed = runtime.parse("<math><mi>x</mi><mo>+</mo><mn>1</mn></math>")
model = parsed.model
abort "smoke: the parse produced no model" unless model.is_a?(Hash) && !model.empty?

begin
  runtime.render(model, formula_contract: parsed.formula_contract, format: :svg, options: {})
  abort "smoke: a fontless render must refuse, not emit"
rescue Logifos::EngineError => e
  abort "smoke: unexpected refusal code #{e.code}" unless %w[MISSING_FONT INVALID_REQUEST].include?(e.code)
end

font_path = ENV["LOGIFOS_FONT"].to_s
receipt_checked = false
unless font_path.empty?
  bytes = File.binread(font_path)
  result = runtime.render_mathml("<math><mi>x</mi><mo>+</mo><mn>1</mn></math>",
                                 fonts: [Logifos::NativeRuntime.font(id: "audit", bytes: bytes)])
  receipt = result.receipt
  abort "smoke: the render result carries no receipt" unless receipt.is_a?(Logifos::Receipt)
  abort "smoke: the receipt does not verify its document" unless receipt.verify?(result.svg)
  abort "smoke: a changed document verified against its receipt" if receipt.verify?("#{result.svg} ")
  abort "smoke: the receipt's engine version differs from the loaded engine" unless
    receipt.engine_version == runtime.library.engine_version
  abort "smoke: the receipt does not name the supplied face" unless
    receipt.fonts == [Logifos::ReceiptFont.new(id: "audit", sha256: Digest::SHA256.hexdigest(bytes), face_index: 0)]
  abort "smoke: the receipt's contract differs from the parse contract" unless
    receipt.formula_contract == parsed.formula_contract
  receipt_checked = true
end

puts "logifos smoke: engine #{runtime.library.engine_version} loaded, parsed, gated" \
     "#{receipt_checked ? ", receipt verified" : ""}"
