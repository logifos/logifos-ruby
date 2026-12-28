# frozen_string_literal: true

require "digest"
require "logifos"

RSpec.describe Logifos::Png, :aggregate_failures do
  let(:svg) do
    '<svg xmlns="http://www.w3.org/2000/svg" width="10px" height="10px" viewBox="0 0 10 10">' \
      '<rect width="10" height="10" fill="#000000"/></svg>'
  end
  let(:contract) do
    { "origin" => "https://github.com/plurimath/plurimath-rs",
      "revision" => "1b814417eca56434b3b47762617217d9a6b80475",
      "schema_path" => "plurimath-facade/src/model.rs",
      "sha256" => "6fc084ad002863b5910b556b8a18b3ebf666b147b8a4d700202460fa3402e7e1" }
  end
  let(:receipt) do
    { "svg_sha256" => Digest::SHA256.hexdigest(svg), "engine_version" => "0.1.2",
      "fonts" => [{ "id" => "stix", "sha256" => "ab" * 32, "face_index" => 0 }],
      "formula_contract" => contract }
  end
  let(:png_signature) { "\x89PNG\r\n\x1a\n".b }

  def svgpng_available?
    require "svgpng"
    true
  rescue LoadError
    false
  end

  # The conversion through svgpng, skipped where its native package is absent.
  def convert(svg_document, profile: {})
    described_class.render(svg_document, profile: profile)
  rescue Svgpng::UnsupportedPlatformError
    skip "svgpng has no native package for this platform"
  end

  before { skip "the svgpng gem is not installed" unless svgpng_available? }

  it "converts an SVG document to PNG bytes at its viewport" do
    result = convert(svg)

    expect(result).to be_a(Logifos::PngResult)
    expect(result.png.byteslice(0, 8)).to eq(png_signature)
    expect([result.width, result.height]).to eq([10, 10])
    expect(result.to_s).to eq(result.png)
  end

  it "carries svgpng's profile: scale and dimensions" do
    scaled = convert(svg, profile: { scale: "2" })
    expect([scaled.width, scaled.height]).to eq([20, 20])

    sized = convert(svg, profile: { width: 30, height: 30 })
    expect([sized.width, sized.height]).to eq([30, 30])
  end

  it "converts a render result through SvgResult#to_png" do
    result = Logifos::SvgResult.from_wire({ "svg" => svg, "receipt" => receipt })
    png = result.to_png

    expect(png).to be_a(Logifos::PngResult)
    expect(png.png.byteslice(0, 8)).to eq(png_signature)
    expect([png.width, png.height]).to eq([10, 10])
  end
end
