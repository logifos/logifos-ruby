# frozen_string_literal: true

require "logifos"

RSpec.describe Logifos::BatchResult, :aggregate_failures do
  let(:failure) do
    { "code" => "INVALID_SOURCE", "message" => "parse failed", "path" => "/source", "stage" => "contract" }
  end
  let(:items) do
    [{ "ok" => true, "result" => { "svg" => "<svg/>" } },
     { "ok" => false, "error" => failure }]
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
