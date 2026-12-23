# frozen_string_literal: true

require "json"
require "logifos"
require "open3"
require "rbconfig"
require_relative "../support/native_library_fixture"

# Ruby's Windows Ractor support is experimental and the parallel take/value
# path hangs there (ruby/ruby scheduler); gate these specs to non-Windows,
# as parsanol-ruby's ractor spec does.
RACTOR_SPECS = RUBY_ENGINE == "ruby" && defined?(Ractor) && !/mswin|mingw|windows/.match?(RUBY_PLATFORM)

RSpec.describe "Logifos with Ruby Ractors", :aggregate_failures, if: RACTOR_SPECS do
  # Ruby 4.0 removed Ractor#take in favour of #value.
  def ractor_value(ractor)
    ractor.respond_to?(:value) ? ractor.value : ractor.take
  end

  def queries_inside_ractor(path)
    ractor_value(Ractor.new(path) do |library_path|
      library = Logifos::NativeLibrary.new(library_path: library_path, required_features: 3)
      [library.abi_version, library.schema_version, library.engine_version, library.features]
    end)
  end

  def exchange_inside_ractor(path)
    ractor_value(Ractor.new(path) do |library_path|
      Logifos::NativeLibrary.new(library_path: library_path, required_features: 3).exchange("{}")
    end)
  end

  def negotiate_inside_ractor(path)
    ractor_value(Ractor.new(path) do |library_path|
      Logifos::NativeRuntime.new(library_path: library_path).negotiate
    end)
  end

  def extension_negotiate_ractor
    ractor_value(Ractor.new { Logifos::NativeRuntime.new.negotiate })
  end

  def extension_parse_ractor
    ractor_value(Ractor.new { Logifos::NativeRuntime.new.parse("<math><mi>x</mi><mo>+</mo><mn>1</mn></math>").model })
  end

  def fresh_process_ractor_negotiate
    script = <<~RUBY
      require "logifos"
      ractor = Ractor.new { Logifos::NativeRuntime.new.negotiate.implemented_operations }
      puts (ractor.respond_to?(:value) ? ractor.value : ractor.take).join(",")
    RUBY
    lib = File.expand_path("../../lib", __dir__)
    stdout, stderr, status = Open3.capture3(RbConfig.ruby, "-I", lib, "-e", script)
    raise "child failed: #{stderr}" unless status.success?

    stdout.strip
  end

  let(:fixture_path) { NativeLibraryFixture.path }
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
  let(:capabilities_result) do
    { "kind" => "capabilities", "abi_versions" => [1], "schema_versions" => [1],
      "implemented_operations" => %w[negotiate parse render batch], "outputs" => ["svg"],
      "formula_contract" => contract, "syntax_contract" => nil, "limits" => limits }
  end
  let(:reply) do
    JSON.generate("abi_version" => 1, "schema_version" => 1, "ok" => true, "result" => capabilities_result)
  end

  describe "the context architecture" do
    def context_object_id
      ractor_value(Ractor.new { Logifos::RactorSupport.fetch(:context) { Object.new }.object_id })
    end

    it "names the main Ractor only on the main Ractor" do
      inside = ractor_value(Ractor.new { Logifos::RactorSupport.main_ractor? })

      expect(Logifos::RactorSupport.main_ractor?).to be(true)
      expect(inside).to be(false)
    end

    it "gives every Ractor its own context store" do
      marks = Array.new(2) { context_object_id }

      expect(marks.uniq.size).to eq(2)
    end
  end

  describe "the module-level facade in a worker" do
    before { skip "the compiled extension is not available" unless Logifos::Native.available? }

    it "runs the public API inside a Ractor with no setup" do
      operations = ractor_value(Ractor.new { Logifos.context.negotiate.implemented_operations })

      expect(operations).to include("negotiate", "parse", "render", "batch")
    end

    it "memoizes one default context per Ractor and keeps it out of workers" do
      same = ractor_value(Ractor.new { Logifos.context.equal?(Logifos.context) })
      worker_id = ractor_value(Ractor.new { Logifos.context.object_id })

      expect(same).to be(true)
      expect(worker_id).not_to eq(Logifos.context.object_id)
    end
  end

  describe "the ffi cdylib tier" do
    it "binds the library and reads its queries inside a Ractor" do
      answers = NativeLibraryFixture.control { queries_inside_ractor(NativeLibraryFixture.path) }

      expect(answers).to eq([1, 1, "9.0.0", 3])
    end

    it "exchanges request bytes and frees the response inside a Ractor" do
      NativeLibraryFixture.control(response_hex: reply.unpack1("H*")) do
        expect(exchange_inside_ractor(NativeLibraryFixture.path)).to eq(reply)
        expect(NativeLibraryFixture.state).to include("requests" => 1, "frees" => 1, "leaks" => 0)
      end
    end

    it "negotiates a typed result inside a Ractor" do
      negotiated = NativeLibraryFixture.control(response_hex: reply.unpack1("H*")) do
        negotiate_inside_ractor(NativeLibraryFixture.path)
      end

      expect(negotiated).to be_a(Logifos::Capabilities)
      expect(negotiated.limits.batch_items).to eq(1_024)
    end

    it "hashes font bytes inside a Ractor" do
      font = ractor_value(Ractor.new { Logifos::NativeRuntime.font(id: "Example", bytes: "abc") })

      expect(font[:id]).to eq("Example")
      expect(font[:sha256]).to eq(Digest::SHA256.hexdigest("abc"))
    end

    it "negotiates concurrently in parallel Ractors" do
      NativeLibraryFixture.control(response_hex: reply.unpack1("H*")) do
        results = Array.new(4) { negotiate_inside_ractor(NativeLibraryFixture.path) }

        expect(results.map(&:kind)).to all(eq("capabilities"))
        expect(NativeLibraryFixture.state).to include("requests" => 4, "frees" => 4, "leaks" => 0)
      end
    end
  end

  describe "the MRI extension tier" do
    before { skip "the compiled extension is not available" unless Logifos::Native.available? }

    it "negotiates inside a Ractor" do
      negotiated = extension_negotiate_ractor

      expect(negotiated.implemented_operations).to include("negotiate", "parse", "render", "batch")
    end

    it "parses MathML in parallel Ractors to the same model" do
      models = Array.new(4) { extension_parse_ractor }

      expect(models.map { |model| model["class"] }).to all(eq("Math::Formula"))
      expect(models.uniq.size).to eq(1)
    end

    it "resolves the extension at require time, so a worker reads the global state" do
      expect(fresh_process_ractor_negotiate).to eq("negotiate,parse,render,batch")
    end
  end
end
