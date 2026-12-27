# frozen_string_literal: true

require "logifos"

RSpec.describe Logifos::ReceiptFont, :aggregate_failures do
  let(:wire) { { "id" => "stix", "sha256" => "ab" * 32, "face_index" => 0 } }

  it "reads the face by name" do
    font = described_class.from_wire(wire)

    expect(font).to have_attributes(id: "stix", sha256: "ab" * 32, face_index: 0)
    expect(font.to_h).to eq(id: "stix", sha256: "ab" * 32, face_index: 0)
  end

  it "compares by value" do
    expect(described_class.from_wire(wire)).to eq(described_class.from_wire(wire.dup))
    expect(described_class.from_wire(wire.merge("face_index" => 1)))
      .not_to eq(described_class.from_wire(wire))
  end

  it "is frozen and Ractor-shareable" do
    font = described_class.from_wire(wire)

    expect(font).to be_frozen
    expect(Ractor.shareable?(font)).to be(true)
  end

  %w[id sha256 face_index].each do |field|
    it "refuses a face without #{field}" do
      expect { described_class.from_wire(wire.except(field)) }
        .to raise_error(Logifos::ProtocolError, /receipt font/)
    end
  end

  it "refuses a face with an extra field or a wrong type" do
    expect { described_class.from_wire(wire.merge("extra" => 1)) }
      .to raise_error(Logifos::ProtocolError, /receipt font/)
    expect { described_class.from_wire(wire.merge("face_index" => "0")) }
      .to raise_error(Logifos::ProtocolError, /receipt font/)
    expect { described_class.from_wire("stix") }.to raise_error(Logifos::ProtocolError, /receipt font/)
  end
end
