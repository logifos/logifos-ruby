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
end
