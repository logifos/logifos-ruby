# frozen_string_literal: true

require "logifos"

RSpec.describe Logifos::BatchResult, :aggregate_failures do
  let(:failure) do
    { "code" => "INVALID_SOURCE", "message" => "parse failed", "path" => "/source", "stage" => "contract" }
  end
  let(:items) do
    [{ "ok" => true, "result" => { "svg" => "<svg/>", "receipt" => receipt } },
     { "ok" => false, "error" => failure }]
  end
  let(:receipt) do
    { "svg_sha256" => Digest::SHA256.hexdigest("<svg/>"), "engine_version" => "0.1.2",
      "fonts" => [{ "id" => "stix", "sha256" => "ab" * 32, "face_index" => 0 }],
      "formula_contract" => { "origin" => "https://github.com/plurimath/plurimath-rs",
                              "revision" => "1b814417eca56434b3b47762617217d9a6b80475",
                              "schema_path" => "plurimath-facade/src/model.rs",
                              "sha256" => "6fc084ad002863b5910b556b8a18b3ebf666b147b8a4d700202460fa3402e7e1" } }
  end
  let(:result) { described_class.from_wire({ "items" => items }) }

  it "reads one typed outcome per item in order" do
    expect(result.items.map(&:ok?)).to eq([true, false])
    expect(result.items.first.result).to be_a(Logifos::SvgResult)
    expect(result.items.last.error.code).to eq("INVALID_SOURCE")
  end

  it "refuses a malformed batch result" do
    expect { described_class.from_wire({}) }.to raise_error(Logifos::ProtocolError, /batch result/)
    expect { described_class.from_wire({ "items" => "x" }) }.to raise_error(Logifos::ProtocolError, /batch result/)
  end
end
