# frozen_string_literal: true

require "logifos"

RSpec.describe Logifos::ContractIdentity, :aggregate_failures do
  let(:wire) do
    {
      "origin" => "https://github.com/plurimath/plurimath-rs",
      "revision" => "1b814417eca56434b3b47762617217d9a6b80475",
      "schema_path" => "plurimath-facade/src/model.rs",
      "sha256" => "6fc084ad002863b5910b556b8a18b3ebf666b147b8a4d700202460fa3402e7e1"
    }
  end

  it "reads the interface fields by name" do
    expect(described_class.from_wire(wire)).to have_attributes(
      origin: wire["origin"], revision: wire["revision"],
      schema_path: wire["schema_path"], sha256: wire["sha256"]
    )
  end

  it "round-trips to the wire hash" do
    expect(described_class.from_wire(wire).to_h).to eq(wire.transform_keys(&:to_sym))
  end

  it "compares by value" do
    expect(described_class.from_wire(wire)).to eq(described_class.from_wire(wire.dup))
  end

  %w[origin revision schema_path sha256].each do |field|
    it "refuses an identity without #{field}" do
      expect { described_class.from_wire(wire.except(field)) }
        .to raise_error(Logifos::ProtocolError, /contract identity/)
    end
  end

  it "refuses an identity with an extra field or a non-string value" do
    expect { described_class.from_wire(wire.merge("extra" => "x")) }
      .to raise_error(Logifos::ProtocolError, /contract identity/)
    expect { described_class.from_wire(wire.merge("origin" => 1)) }
      .to raise_error(Logifos::ProtocolError, /contract identity/)
  end

  it "refuses an identity that is not a hash" do
    expect { described_class.from_wire(["origin"]) }.to raise_error(Logifos::ProtocolError, /contract identity/)
  end
end
