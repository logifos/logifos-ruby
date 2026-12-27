# frozen_string_literal: true

require "logifos"

RSpec.describe Logifos::Receipt, :aggregate_failures do
  let(:contract) do
    { "origin" => "https://github.com/plurimath/plurimath-rs",
      "revision" => "1b814417eca56434b3b47762617217d9a6b80475",
      "schema_path" => "plurimath-facade/src/model.rs",
      "sha256" => "6fc084ad002863b5910b556b8a18b3ebf666b147b8a4d700202460fa3402e7e1" }
  end
  let(:face) { { "id" => "stix", "sha256" => "ab" * 32, "face_index" => 0 } }
  let(:wire) do
    { "svg_sha256" => "cd" * 32, "engine_version" => "0.1.2", "fonts" => [face],
      "formula_contract" => contract }
  end

  def reversed_wire
    other = { "id" => "cambria", "sha256" => "ef" * 32, "face_index" => 1 }
    wire.merge("fonts" => [other, face])
  end

  def expected_to_h
    { svg_sha256: "cd" * 32, engine_version: "0.1.2", fonts: [{ id: "stix", sha256: "ab" * 32, face_index: 0 }],
      formula_contract: { origin: contract["origin"], revision: contract["revision"],
                          schema_path: contract["schema_path"], sha256: contract["sha256"] } }
  end

  it "reads the four fields by name" do
    receipt = described_class.from_wire(wire)

    expect(receipt).to have_attributes(svg_sha256: "cd" * 32, engine_version: "0.1.2")
    expect(receipt.fonts).to eq([Logifos::ReceiptFont.from_wire(face)])
    expect(receipt.formula_contract).to eq(Logifos::ContractIdentity.from_wire(contract))
  end

  it "round-trips to the wire hash" do
    expect(described_class.from_wire(wire).to_h).to eq(expected_to_h)
  end

  it "compares by value" do
    expect(described_class.from_wire(wire)).to eq(described_class.from_wire(wire.dup))
    expect(described_class.from_wire(wire.merge("engine_version" => "0.1.3")))
      .not_to eq(described_class.from_wire(wire))
  end

  it "lists the faces in fallback order" do
    expect(described_class.from_wire(reversed_wire).fonts.map(&:id)).to eq(%w[cambria stix])
  end

  it "is frozen and Ractor-shareable" do
    receipt = described_class.from_wire(wire)

    expect(receipt).to be_frozen
    expect([receipt.fonts.frozen?, *receipt.fonts.map(&:frozen?)]).to all(be(true))
    expect(Ractor.shareable?(receipt)).to be(true)
  end

  %w[svg_sha256 engine_version fonts formula_contract].each do |field|
    it "refuses a receipt without #{field}" do
      expect { described_class.from_wire(wire.except(field)) }
        .to raise_error(Logifos::ProtocolError, /render receipt/)
    end
  end

  def malformed_receipts
    [wire.merge("extra" => 1), wire.merge("fonts" => "stix"), wire.merge("formula_contract" => "pinned"), "receipt"]
  end

  def expect_refused(value)
    expect { described_class.from_wire(value) }.to raise_error(Logifos::ProtocolError, /render receipt/)
  end

  it "refuses a receipt with an extra field or a wrong type" do
    malformed_receipts.each { |bad| expect_refused(bad) }
  end

  describe "#verify?" do
    let(:document) { "<svg xmlns=\"http://www.w3.org/2000/svg\"><path/></svg>" }
    let(:receipt) { described_class.from_wire(wire.merge("svg_sha256" => Digest::SHA256.hexdigest(document))) }

    it "names the document its svg_sha256 hashes" do
      expect(receipt.verify?(document)).to be(true)
    end

    it "refuses a document changed by a byte or replaced" do
      expect(receipt.verify?(document.sub("<path/>", "<path />"))).to be(false)
      expect(receipt.verify?("#{document} ")).to be(false)
      expect(receipt.verify?("")).to be(false)
    end
  end
end
