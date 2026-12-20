# frozen_string_literal: true

require "logifos"

RSpec.describe Logifos::ParsedFormula, :aggregate_failures do
  let(:contract) do
    {
      "origin" => "https://github.com/plurimath/plurimath-rs",
      "revision" => "1b814417eca56434b3b47762617217d9a6b80475",
      "schema_path" => "plurimath-facade/src/model.rs",
      "sha256" => "6fc084ad002863b5910b556b8a18b3ebf666b147b8a4d700202460fa3402e7e1"
    }
  end
  let(:wire) { { "model" => { "class" => "Math::Formula", "fields" => {} }, "formula_contract" => contract } }

  it "reads the model" do
    expect(described_class.from_wire(wire).model).to eq(wire["model"])
  end

  it "reads the contract as a typed identity" do
    formula_contract = described_class.from_wire(wire).formula_contract

    expect(formula_contract).to be_a(Logifos::ContractIdentity)
    expect(formula_contract.revision).to eq(contract["revision"])
  end

  it "refuses a malformed parse result" do
    expect { described_class.from_wire(wire.except("formula_contract")) }
      .to raise_error(Logifos::ProtocolError, /parse result/)
    expect { described_class.from_wire(wire.merge("model" => [])) }
      .to raise_error(Logifos::ProtocolError, /parse result/)
  end
end
