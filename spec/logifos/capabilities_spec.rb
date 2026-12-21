# frozen_string_literal: true

require "logifos"

RSpec.describe Logifos::Capabilities, :aggregate_failures do
  let(:contract) do
    {
      "origin" => "https://github.com/plurimath/plurimath-rs",
      "revision" => "1b814417eca56434b3b47762617217d9a6b80475",
      "schema_path" => "plurimath-facade/src/model.rs",
      "sha256" => "6fc084ad002863b5910b556b8a18b3ebf666b147b8a4d700202460fa3402e7e1"
    }
  end
  let(:limits) do
    {
      "request_bytes" => 8_388_608, "json_depth" => 32, "source_bytes" => 65_536,
      "tree_nodes" => 100_000, "tree_depth" => 128, "font_count" => 16,
      "font_bytes" => 4_194_304, "total_font_bytes" => 4_194_304,
      "response_bytes" => 8_388_608, "glyphs" => 100_000, "batch_items" => 1_024
    }
  end
  let(:wire) do
    {
      "kind" => "capabilities", "abi_versions" => [1], "schema_versions" => [1],
      "implemented_operations" => %w[negotiate parse render batch], "outputs" => ["svg"],
      "formula_contract" => contract, "syntax_contract" => nil, "limits" => limits
    }
  end

  it "reads the kind and the wire version arrays" do
    capabilities = described_class.from_wire(wire)

    expect(capabilities.kind).to eq("capabilities")
    expect([capabilities.abi_versions, capabilities.schema_versions]).to eq([[1], [1]])
  end

  it "reads the implemented operations and outputs" do
    capabilities = described_class.from_wire(wire)

    expect(capabilities.implemented_operations).to eq(%w[negotiate parse render batch])
    expect(capabilities.outputs).to eq(["svg"])
  end

  it "reads the Formula contract as a typed identity" do
    capabilities = described_class.from_wire(wire)

    expect(capabilities.formula_contract).to be_a(Logifos::ContractIdentity)
    expect(capabilities.formula_contract.sha256).to eq(contract["sha256"])
    expect(capabilities.syntax_contract).to be_nil
  end

  it "reads a syntax contract when the engine advertises one" do
    capabilities = described_class.from_wire(wire.merge("syntax_contract" => contract))

    expect(capabilities.syntax_contract).to be_a(Logifos::ContractIdentity)
  end

  it "reads the limits as a typed result" do
    capabilities = described_class.from_wire(wire)

    expect(capabilities.limits).to be_a(Logifos::Limits)
    expect(capabilities.limits.request_bytes).to eq(8_388_608)
  end

  it "refuses a capabilities result of another kind" do
    expect { described_class.from_wire(wire.merge("kind" => "other")) }
      .to raise_error(Logifos::ProtocolError, /capabilities/)
  end

  it "refuses a capabilities result with missing, extra or mistyped fields" do
    expect { described_class.from_wire(wire.except("outputs")) }.to raise_error(Logifos::ProtocolError)
    expect { described_class.from_wire(wire.merge("outputs" => "svg")) }.to raise_error(Logifos::ProtocolError)
    expect { described_class.from_wire(wire.merge("formula_contract" => {})) }.to raise_error(Logifos::ProtocolError)
    expect { described_class.from_wire(wire.merge("limits" => {})) }.to raise_error(Logifos::ProtocolError)
  end
end
