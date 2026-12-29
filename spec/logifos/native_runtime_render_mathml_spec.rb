# frozen_string_literal: true

require "logifos"

RSpec.describe Logifos::NativeRuntime, :aggregate_failures do
  let(:library_path) do
    ENV.fetch("LOGIFOS_LIBRARY_PATH") do
      committed = File.expand_path("../../lib/logifos/native/#{Gem::Platform.local}/logifos.dylib", __dir__)
      committed if File.file?(committed)
    end
  end
  let(:font_path) do
    ENV.fetch("LOGIFOS_FONT") do
      sibling = File.expand_path("../../../logifos-rs/corpus/fonts/stix-two-math/STIXTwoMath-Regular.ttf", __dir__)
      sibling if File.file?(sibling)
    end
  end
  let(:stix_fonts) { [described_class.font(id: "stix", bytes: File.binread(font_path))] }

  before do
    skip "no logifos native library available (set LOGIFOS_LIBRARY_PATH)" unless library_path
    skip "no grading font available (set LOGIFOS_FONT)" unless font_path
  end

  it "requires font bytes to be a String" do
    expect { described_class.font(id: "stix", bytes: 42) }.to raise_error(ArgumentError, /String/)
  end

  it "renders a MathML document end to end with the caller's fonts" do
    runtime = described_class.new(library_path: library_path)
    fonts = [described_class.font(id: "stix", bytes: File.binread(font_path))]
    result = runtime.render_mathml("<math><mi>x</mi></math>", fonts: fonts)

    expect(result).to be_a(Logifos::SvgResult)
    expect(result.svg).to include("<svg", "viewBox")
  end

  it "carries the receipt of what produced the document" do
    runtime = described_class.new(library_path: library_path)
    result = runtime.render_mathml("<math><mi>x</mi></math>", fonts: stix_fonts)

    expect_verified_receipt(runtime, result)
  end

  it "lists the receipt's faces in fallback order" do
    runtime = described_class.new(library_path: library_path)
    result = runtime.render_mathml("<math><mi>x</mi></math>", fonts: two_fonts)

    expect(result.receipt.fonts.map(&:id)).to eq(%w[cambria stix])
  end

  it "parses MathML into a typed formula with its contract identity" do
    parsed = described_class.new(library_path: library_path).parse("<math><mi>x</mi></math>")

    expect(parsed).to be_a(Logifos::ParsedFormula)
    expect(parsed.formula_contract).to be_a(Logifos::ContractIdentity)
  end

  it "renders under a parsed contract identity" do
    runtime = described_class.new(library_path: library_path)
    parsed = runtime.parse("<math><mi>x</mi></math>")
    options = { fonts: stix_fonts, fallback_order: ["stix"] }
    result = runtime.render(parsed.model, formula_contract: parsed.formula_contract, options: options)

    expect(result.svg).to include("<svg")
  end

  it "renders with a configuration of the families through the wire" do
    runtime = described_class.new(library_path: library_path)
    config = Logifos::Config.from_hash(structures: { bracket: { center_on_axis: true } }, alt_text: "latex")
    result = runtime.render_mathml("<math><mi>x</mi></math>", fonts: stix_fonts, config: config)

    expect(result.svg).to include("<svg", "<desc>")
  end

  def mathjax_script_renders(runtime, config)
    [
      "<math><msup><mi>x</mi><mn>2</mn></msup></math>",
      '<math displaystyle="false"><msup><mi>x</mi><mn>2</mn></msup></math>',
      '<math displaystyle="true"><msup><mi>x</mi><mn>2</mn></msup></math>'
    ].map { |source| runtime.render_mathml(source, fonts: stix_fonts, config: config) }
  end

  it "reads a source in MathJax's display convention under the mathjax profile" do
    runtime = described_class.new(library_path: library_path)
    inline, explicit, shown = mathjax_script_renders(runtime, Logifos::Config.from_hash(profile: "mathjax"))

    expect(inline.svg).to eq(explicit.svg)
    expect(inline.svg).not_to eq(shown.svg)
  end

  it "keeps the render options (fonts, fallback_order) off the parse" do
    runtime = described_class.new(library_path: library_path)
    options = { fallback_order: %w[stix cambria] }
    result = runtime.render_mathml("<math><mi>x</mi></math>", fonts: two_fonts, options: options)

    expect(result.svg).to include("<svg", "viewBox")
    expect(result.receipt.fonts.map(&:id)).to eq(%w[stix cambria])
  end

  it "raises the typed core refusal when the MathML is invalid" do
    runtime = described_class.new(library_path: library_path)
    fonts = [described_class.font(id: "stix", bytes: File.binread(font_path))]

    expect { runtime.render_mathml("<math><mi>x</mi>", fonts: fonts) }
      .to raise_error(Logifos::EngineError)
  end

  it "parses LaTeX into a typed formula with its contract identity" do
    runtime = described_class.new(library_path: library_path)
    parsed = runtime.parse_latex("x + 1")

    expect(parsed).to be_a(Logifos::ParsedFormula)
    expect(parsed.formula_contract).to be_a(Logifos::ContractIdentity)
  end

  it "renders a LaTeX source end to end through the caller's fonts" do
    runtime = described_class.new(library_path: library_path)
    result = runtime.render_latex("x + 1", fonts: stix_fonts)

    expect(result).to be_a(Logifos::SvgResult)
    expect(result.svg).to include("<svg", "viewBox")
  end

  it "raises the typed core refusal when the LaTeX is invalid" do
    runtime = described_class.new(library_path: library_path)

    expect { runtime.parse_latex("\\frac{a}{") }
      .to raise_error(Logifos::EngineError) { |e| expect([e.code, e.path]).to eq(%w[INVALID_SOURCE /source]) }
  end

  it "batches parse items into typed results in request order" do
    items = [{ op: "parse", format: "mathml", source: "<math><mi>x</mi></math>" },
             { op: "parse", format: "latex", source: "x + 1" }]
    result = described_class.new(library_path: library_path).batch(items)

    expect(result.items.map(&:ok?)).to eq([true, true])
    expect(result.items.map(&:result)).to all(be_a(Logifos::ParsedFormula))
  end

  it "renders many sources in batches, keeping source order and per-item refusals" do
    runtime = described_class.new(library_path: library_path)
    outcomes = runtime.render_many(["x + 1", "\\frac{a}{", "y"], fonts: stix_fonts, notation: :latex)

    expect_render_many_outcomes(outcomes)
  end

  def expect_render_many_outcomes(outcomes)
    expect(outcomes.map(&:ok?)).to eq([true, false, true])
    expect_rendered_svgs(outcomes)
    expect(outcomes[1].result).to be_nil
    expect_invalid_source(outcomes[1])
  end

  def expect_rendered_svgs(outcomes)
    expect(outcomes.values_at(0, 2).map { |outcome| outcome.result.svg }).to all(include("<svg", "viewBox"))
  end

  def expect_invalid_source(outcome)
    expect(outcome.error).to have_attributes(code: "INVALID_SOURCE", path: "/source")
  end

  # The receipt names the document, the loaded engine, the supplied face and
  # the parse's contract identity (rs#267), and is Ractor-shareable.
  def expect_verified_receipt(runtime, result)
    expect_document_receipt(result)
    expect_engine_receipt(runtime, result.receipt)
    expect(Ractor.shareable?(result.receipt)).to be(true)
  end

  def expect_engine_receipt(runtime, receipt)
    expect(receipt.engine_version).to eq(runtime.library.engine_version)
    expect(receipt.formula_contract).to eq(runtime.parse("<math><mi>x</mi></math>").formula_contract)
  end

  def expect_document_receipt(result)
    receipt = result.receipt
    expect(receipt).to be_a(Logifos::Receipt)
    expect(receipt.svg_sha256).to eq(Digest::SHA256.hexdigest(result.svg))
    expect(receipt.fonts).to eq([Logifos::ReceiptFont.new(id: "stix", sha256: font_sha256, face_index: 0)])
  end

  def two_fonts
    [described_class.font(id: "cambria", bytes: File.binread(font_path)),
     described_class.font(id: "stix", bytes: File.binread(font_path))]
  end

  def font_sha256
    Digest::SHA256.hexdigest(File.binread(font_path))
  end
end
