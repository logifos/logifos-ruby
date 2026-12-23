# frozen_string_literal: true

require "logifos"

RSpec.describe Logifos::ErrorDetails, :aggregate_failures do
  let(:details) do
    { "code" => "INVALID_SOURCE", "message" => "parse failed", "path" => "/source", "stage" => "contract" }
  end

  it "reads the refusal fields" do
    error = described_class.from_wire(details)

    expect(error).to have_attributes(code: "INVALID_SOURCE", message: "parse failed", path: "/source",
                                     stage: "contract")
  end

  it "refuses a malformed refusal" do
    expect { described_class.from_wire(details.except("path")) }
      .to raise_error(Logifos::ProtocolError, /error details/)
    expect { described_class.from_wire(details.merge("message" => nil)) }
      .to raise_error(Logifos::ProtocolError, /error details/)
  end
end
