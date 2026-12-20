# frozen_string_literal: true

require "logifos"

RSpec.describe Logifos::SvgResult, :aggregate_failures do
  let(:svg) { '<svg xmlns="http://www.w3.org/2000/svg"/>' }

  it "reads the document" do
    result = described_class.from_wire({ "svg" => svg })

    expect(result.svg).to eq(svg)
    expect(result.to_s).to eq(svg)
  end

  it "refuses a malformed render result" do
    expect { described_class.from_wire({}) }.to raise_error(Logifos::ProtocolError, /render result/)
    expect { described_class.from_wire({ "svg" => 1 }) }.to raise_error(Logifos::ProtocolError, /render result/)
    expect { described_class.from_wire({ "svg" => svg, "metrics" => {} }) }
      .to raise_error(Logifos::ProtocolError, /render result/)
  end
end
