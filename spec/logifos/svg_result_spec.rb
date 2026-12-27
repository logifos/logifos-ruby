# frozen_string_literal: true

require "logifos"

RSpec.describe Logifos::SvgResult, :aggregate_failures do
  let(:svg) { '<svg xmlns="http://www.w3.org/2000/svg"/>' }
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
  let(:wire) { { "svg" => svg, "receipt" => receipt } }

  def expect_receipt(result)
    expect(result.receipt).to be_a(Logifos::Receipt)
    expect(result.receipt.svg_sha256).to eq(Digest::SHA256.hexdigest(result.svg))
    expect_receipt_identity(result.receipt)
  end

  def expect_receipt_identity(receipt)
    expect(receipt.engine_version).to eq("0.1.2")
    expect(receipt.formula_contract).to eq(Logifos::ContractIdentity.from_wire(contract))
    expect(receipt.fonts.map(&:to_h)).to eq([{ id: "stix", sha256: "ab" * 32, face_index: 0 }])
  end

  it "reads the document and its receipt" do
    result = described_class.from_wire(wire)

    expect([result.svg, result.to_s]).to eq([svg, svg])
    expect_receipt(result)
  end

  def malformed_results
    [{}, { "svg" => 1, "receipt" => receipt }, { "svg" => svg, "receipt" => "none" },
     { "svg" => svg, "receipt" => receipt, "metrics" => {} }, { "svg" => svg }]
  end

  def malformed_receipts
    [receipt.except("svg_sha256"), receipt.merge("fonts" => "stix"), receipt.merge("engine_version" => 1)]
  end

  def with_receipt(bad)
    { "svg" => svg, "receipt" => bad }
  end

  def expect_refused(hash, message)
    expect { described_class.from_wire(hash) }.to raise_error(Logifos::ProtocolError, message)
  end

  it "refuses a malformed render result" do
    malformed_results.each { |bad| expect_refused(bad, /render result/) }
  end

  it "refuses a malformed receipt" do
    malformed_receipts.each { |bad| expect_refused(with_receipt(bad), /render receipt/) }
    expect_refused(with_receipt(receipt.merge("fonts" => [{ "id" => "stix" }])), /receipt font/)
  end
end
