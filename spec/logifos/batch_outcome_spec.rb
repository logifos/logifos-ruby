# frozen_string_literal: true

require "logifos"

RSpec.describe Logifos::BatchOutcome, :aggregate_failures do
  let(:model) { { "class" => "Math::Formula", "fields" => {} } }
  let(:contract) do
    { "origin" => "https://github.com/plurimath/plurimath-rs",
      "revision" => "1b814417eca56434b3b47762617217d9a6b80475",
      "schema_path" => "plurimath-facade/src/model.rs",
      "sha256" => "6fc084ad002863b5910b556b8a18b3ebf666b147b8a4d700202460fa3402e7e1" }
  end
  let(:failure) do
    { "code" => "INVALID_SOURCE", "message" => "parse failed", "path" => "/source", "stage" => "contract" }
  end
  let(:parsed_wire) { { "ok" => true, "result" => { "model" => model, "formula_contract" => contract } } }
  let(:engine_error) do
    Logifos::EngineError.new(code: "RESOURCE_LIMIT", message: "too large", path: "/options", stage: "contract")
  end

  def malformed
    [{}, { "ok" => true }, { "ok" => true, "result" => {} },
     { "ok" => true, "result" => { "svg" => "<svg/>" }, "error" => nil },
     { "ok" => "yes", "result" => { "svg" => "<svg/>" } },
     { "ok" => false }, { "ok" => false, "error" => { "code" => "INVALID_SOURCE" } }]
  end

  it "carries a parsed formula result" do
    outcome = described_class.from_wire(parsed_wire)

    expect([outcome.ok?, outcome.error]).to eq([true, nil])
    expect(outcome.result).to be_a(Logifos::ParsedFormula)
    expect(outcome.result.model).to eq(model)
  end

  it "carries an svg result" do
    outcome = described_class.from_wire({ "ok" => true, "result" => { "svg" => "<svg/>" } })

    expect([outcome.ok?, outcome.error]).to eq([true, nil])
    expect(outcome.result).to be_a(Logifos::SvgResult)
    expect(outcome.result.svg).to eq("<svg/>")
  end

  it "carries a typed refusal" do
    outcome = described_class.from_wire({ "ok" => false, "error" => failure })

    expect([outcome.ok?, outcome.result]).to eq([false, nil])
    expect(outcome.error).to have_attributes(code: "INVALID_SOURCE", path: "/source")
  end

  it "builds a failed outcome from an engine error" do
    outcome = described_class.failure(engine_error)

    expect([outcome.ok?, outcome.result]).to eq([false, nil])
    expect(outcome.error).to have_attributes(code: "RESOURCE_LIMIT", message: "too large",
                                             path: "/options", stage: "contract")
  end

  it "refuses malformed outcomes" do
    malformed.each do |wire|
      expect { described_class.from_wire(wire) }.to raise_error(Logifos::ProtocolError)
    end
  end
end
