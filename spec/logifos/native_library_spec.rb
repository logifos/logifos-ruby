# frozen_string_literal: true

require "logifos"
require_relative "../support/native_library_fixture"

RSpec.describe Logifos::NativeLibrary, :aggregate_failures do
  subject(:library) { described_class.new(library_path: NativeLibraryFixture.path, required_features: 3) }

  let(:fixture) { NativeLibraryFixture }

  # The stand-in engine's answers for an example ride its `answers:` metadata.
  around do |example|
    fixture.control(**example.metadata.fetch(:answers, {})) { example.run }
  end

  { abi: 2, schema: 2 }.each do |answer, value|
    it "rejects incompatible #{answer} before calling transport", answers: { answer => value } do
      expect { library }.to raise_error(Logifos::CompatibilityError)
      expect(fixture.state).to include("requests" => 0, "frees" => 0, "null_frees" => 0)
    end
  end

  it "rejects a library lacking a required feature before calling transport", answers: { features: 1 } do
    expect { library }.to raise_error(Logifos::CompatibilityError, /lacks required features: 3/)
    expect(fixture.state).to include("requests" => 0)
  end

  it "reads the typed answers and ignores unrequested feature bits",
     answers: { features: 3 | (1 << 63), engine_version: "10.2.0" } do
    expect([library.abi_version, library.schema_version, library.engine_version, library.features])
      .to eq([1, 1, "10.2.0", 3 | (1 << 63)])
  end

  it "refuses a library path that is not absolute" do
    expect { described_class.new(library_path: "logifos", required_features: 3) }
      .to raise_error(Logifos::LibraryError, /absolute path/)
  end

  it "maps a load failure without falling back to another library" do
    expect { described_class.new(library_path: File.expand_path(__FILE__), required_features: 3) }
      .to raise_error(Logifos::LibraryError, /cannot load requested native library/)
  end

  { 1 => "INVALID_REQUEST", 2 => "ALLOCATION_FAILED", 3 => "INTERNAL_ERROR",
    99 => "UNKNOWN_TRANSPORT_STATUS" }.each do |status, code|
    it "surfaces transport status #{status} without a response to read", answers: { status: status } do
      library
      expect { library.exchange("{}") }
        .to raise_error(Logifos::TransportError) { |e| expect(e).to have_attributes(status: status, code: code) }
      expect(fixture.state).to include("requests" => 1, "frees" => 0, "null_frees" => 1, "last_input_hex" => "7b7d")
    end
  end

  it "copies the exact response length and frees through the allocating context once",
     answers: { response_hex: "reply\0tail".b.unpack1("H*") } do
    result = library.exchange("α\0β".b)
    expect([result, result.encoding]).to eq(["reply\0tail", Encoding::UTF_8])
    expect_released_response(fixture.state, "α\0β".b)
  end

  it "frees the response before JSON decoding can fail",
     answers: { response_hex: "reply\0tail".b.unpack1("H*") } do
    bytes = library.exchange("{}")
    expect(fixture.state).to include("frees" => 1)
    expect { Logifos::Response.decode(bytes) }.to raise_error(Logifos::ProtocolError)
  end

  def expect_released_response(state, input)
    expect(state).to include("requests" => 1, "frees" => 1, "null_frees" => 0, "foreign_frees" => 0,
                             "leaks" => 0, "last_input_hex" => input.unpack1("H*"))
    expect(state.values_at("allocated", "allocated_len")).to eq(state.values_at("freed", "freed_len"))
    expect(state["allocated_len"]).to eq(10)
  end
end
