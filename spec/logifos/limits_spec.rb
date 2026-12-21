# frozen_string_literal: true

require "logifos"

RSpec.describe Logifos::Limits, :aggregate_failures do
  let(:wire) do
    {
      "request_bytes" => 8_388_608, "json_depth" => 32, "source_bytes" => 65_536,
      "tree_nodes" => 100_000, "tree_depth" => 128, "font_count" => 16,
      "font_bytes" => 4_194_304, "total_font_bytes" => 4_194_304,
      "response_bytes" => 8_388_608, "glyphs" => 100_000, "batch_items" => 1_024
    }
  end

  it "reads every limit by name" do
    expect(described_class.from_wire(wire)).to have_attributes(**wire.transform_keys(&:to_sym))
  end

  it "round-trips to the wire hash" do
    expect(described_class.from_wire(wire).to_h).to eq(wire.transform_keys(&:to_sym))
  end

  it "refuses a limit set that drops or adds a name" do
    expect { described_class.from_wire(wire.except("glyphs")) }.to raise_error(Logifos::ProtocolError, /limits/)
    expect { described_class.from_wire(wire.merge("extra" => 1)) }.to raise_error(Logifos::ProtocolError, /limits/)
  end

  it "refuses a non-integer limit value" do
    expect { described_class.from_wire(wire.merge("glyphs" => "100000")) }
      .to raise_error(Logifos::ProtocolError, /limits/)
  end
end
