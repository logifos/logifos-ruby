# frozen_string_literal: true

require "json"
require "logifos"
require_relative "../support/native_library_fixture"

RSpec.describe Logifos::Context, :aggregate_failures do
  let(:contract) do
    { "origin" => "https://example.invalid/formula", "revision" => "a" * 40,
      "schema_path" => "formula.json", "sha256" => "b" * 64 }
  end
  let(:limits) do
    { "request_bytes" => 8_388_608, "json_depth" => 32, "source_bytes" => 65_536,
      "tree_nodes" => 100_000, "tree_depth" => 128, "font_count" => 16,
      "font_bytes" => 4_194_304, "total_font_bytes" => 4_194_304,
      "response_bytes" => 8_388_608, "glyphs" => 100_000, "batch_items" => 1_024 }
  end
  let(:reply) do
    JSON.generate("abi_version" => 1, "schema_version" => 1, "ok" => true,
                  "result" => { "kind" => "capabilities", "abi_versions" => [1],
                                "schema_versions" => [1],
                                "implemented_operations" => %w[negotiate parse render batch],
                                "outputs" => ["svg"], "formula_contract" => contract,
                                "syntax_contract" => nil, "limits" => limits })
  end

  def fixture_context
    NativeLibraryFixture.control(response_hex: reply.unpack1("H*")) do
      described_class.new(library_path: NativeLibraryFixture.path)
    end
  end

  it "owns a runtime bound to the selected library" do
    context = fixture_context

    expect(context).to be_frozen
    expect([context.runtime.class, context.library_path]).to eq([Logifos::NativeRuntime, NativeLibraryFixture.path])
    expect(context.library.engine_version).to eq("9.0.0")
  end

  it "delegates the operations to its runtime" do
    capabilities = NativeLibraryFixture.control(response_hex: reply.unpack1("H*")) do
      described_class.new(library_path: NativeLibraryFixture.path).negotiate
    end

    expect(capabilities).to be_a(Logifos::Capabilities)
    expect(capabilities.limits.batch_items).to eq(1_024)
  end

  it "refuses both a context and a library_path on the module facade" do
    context = fixture_context
    expect { Logifos.render({}, formula_contract: contract, context: context, library_path: "x") }
      .to raise_error(ArgumentError, /context or library_path/)
  end

  describe "the per-Ractor default context" do
    before { skip "the compiled extension is not available" unless Logifos::Native.available? }

    it "memoizes one default context per Ractor" do
      expect(Logifos.context).to be_a(described_class)
      expect(Logifos.context).to equal(Logifos.context)
    end

    it "negotiates through the module-level facade" do
      operations = Logifos.negotiate.implemented_operations

      expect(operations).to include("negotiate", "parse", "render", "batch")
    end
  end
end
