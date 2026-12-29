# frozen_string_literal: true

require "logifos"
require_relative "../support/native_library_fixture"

RSpec.describe Logifos::NativeRuntime, :aggregate_failures do
  let(:fixture) { NativeLibraryFixture }
  let(:runtime) { described_class.new(library_path: fixture.path) }
  let(:fonts) { [described_class.font(id: "main", bytes: "\x00\xff".b)] }

  def contract
    { "origin" => "urn:test:formula", "revision" => "a" * 40, "schema_path" => "formula.json", "sha256" => "b" * 64 }
  end

  def failure
    { "code" => "INVALID_SOURCE", "message" => "parse failed", "path" => "/source", "stage" => "contract" }
  end

  # The wire envelope in the fixture's hex encoding.
  def envelope_hex(payload)
    JSON.generate({ "abi_version" => 1, "schema_version" => 1 }.merge(payload)).unpack1("H*")
  end

  def reply_hex(result)
    envelope_hex("ok" => true, "result" => result)
  end

  def denied_hex(code: "RESOURCE_LIMIT", message: "limit")
    envelope_hex("ok" => false,
                 "error" => { "code" => code, "message" => message, "path" => "", "stage" => "contract" })
  end

  def parsed_item(index)
    { "ok" => true, "result" => { "model" => { "class" => "Math::Formula", "index" => index },
                                  "formula_contract" => contract } }
  end

  # The wire's render result: the document and its receipt (rs#267).
  def rendered(svg)
    { "svg" => svg,
      "receipt" => { "svg_sha256" => Digest::SHA256.hexdigest(svg), "engine_version" => "0.1.2",
                     "fonts" => [{ "id" => "main", "sha256" => "c" * 64, "face_index" => 0 }],
                     "formula_contract" => contract } }
  end

  def sent_requests
    fixture.state.fetch("inputs").map { |hex| JSON.parse([hex].pack("H*")) }
  end

  def three_sources
    ["<math><mi>a</mi></math>", "<math>", "<math><mi>b</mi></math>"]
  end

  def batch_items
    [{ op: "parse", format: "mathml", source: "<math/>" },
     { op: "parse", format: "latex", source: "\\frac{a}{" }]
  end

  def batch_response
    reply_hex("items" => [parsed_item(0), { "ok" => false, "error" => failure }])
  end

  def batch_request
    { "abi_version" => 1, "schema_version" => 1, "op" => "batch",
      "options" => { "limits" => { "batch_items" => 4 } },
      "items" => [{ "op" => "parse", "format" => "mathml", "source" => "<math/>" },
                  { "op" => "parse", "format" => "latex", "source" => "\\frac{a}{" }] }
  end

  def expect_batch_outcomes(items)
    first, second = items
    expect([first.ok?, second.ok?]).to eq([true, false])
    expect_parsed_outcome(first)
    expect_source_refusal(second)
  end

  def expect_parsed_outcome(outcome)
    expect(outcome.result).to be_a(Logifos::ParsedFormula)
    expect(outcome.result.formula_contract.sha256).to eq("b" * 64)
  end

  def expect_source_refusal(outcome)
    expect(outcome.result).to be_nil
    expect(outcome.error).to have_attributes(code: "INVALID_SOURCE", path: "/source")
  end

  def order_options
    { color: "#000000", limits: { batch_items: 16 } }
  end

  def order_responses
    [reply_hex("items" => [parsed_item(0), { "ok" => false, "error" => failure }, parsed_item(2)]),
     reply_hex("items" => [{ "ok" => true, "result" => rendered("<svg data-i=\"0\"/>") },
                           { "ok" => true, "result" => rendered("<svg data-i=\"2\"/>") }])].join(";")
  end

  def parse_batch_request
    { "abi_version" => 1, "schema_version" => 1, "op" => "batch",
      "options" => { "limits" => { "batch_items" => 16 } },
      "items" => three_sources.map { |source| { "op" => "parse", "format" => "mathml", "source" => source } } }
  end

  def render_batch_request
    { "abi_version" => 1, "schema_version" => 1, "op" => "batch",
      "options" => { "color" => "#000000", "limits" => { "batch_items" => 16 },
                     "fonts" => JSON.parse(JSON.generate(fonts)), "fallback_order" => ["main"] },
      "items" => [{ "op" => "render", "formula" => { "class" => "Math::Formula", "index" => 0 },
                    "formula_contract" => contract, "output" => "svg" },
                  { "op" => "render", "formula" => { "class" => "Math::Formula", "index" => 2 },
                    "formula_contract" => contract, "output" => "svg" }] }
  end

  def expect_order_outcomes(outcomes)
    expect(outcomes.map(&:ok?)).to eq([true, false, true])
    expect([outcomes[0].result.svg, outcomes[2].result.svg]).to eq(["<svg data-i=\"0\"/>", "<svg data-i=\"2\"/>"])
    expect_source_refusal(outcomes[1])
  end

  def notation_responses
    [reply_hex("items" => [parsed_item(0)]),
     reply_hex("items" => [{ "ok" => true, "result" => rendered("<svg/>") }])].join(";")
  end

  def expect_notation_requests
    parse_request, render_request = sent_requests
    expect(parse_request["items"]).to eq([{ "op" => "parse", "format" => "latex", "source" => "x + 1" }])
    expect(parse_request["options"]).to eq({})
    expect(render_request["items"].first["output"]).to eq("svg")
  end

  def fallback_responses
    [denied_hex,
     reply_hex("items" => [parsed_item(0)]),
     reply_hex("items" => [{ "ok" => true, "result" => rendered("<svg data-i=\"0\"/>") }]),
     reply_hex("items" => [{ "ok" => false, "error" => failure }]),
     reply_hex("items" => [parsed_item(2)]),
     reply_hex("items" => [{ "ok" => true, "result" => rendered("<svg data-i=\"2\"/>") }])].join(";")
  end

  def expect_fallback_outcomes(outcomes)
    expect(outcomes.map(&:ok?)).to eq([true, false, true])
    expect(outcomes[2].result.svg).to eq("<svg data-i=\"2\"/>")
    expect_source_refusal(outcomes[1])
  end

  def chunk_responses
    [reply_hex("items" => Array.new(64) { parsed_item(0) }),
     reply_hex("items" => Array.new(64) { { "ok" => true, "result" => rendered("<svg/>") } }),
     reply_hex("items" => [parsed_item(0)]),
     reply_hex("items" => [{ "ok" => true, "result" => rendered("<svg/>") }])].join(";")
  end

  it "sends the batch items under one options block and returns typed outcomes" do
    fixture.control(response_hex: batch_response) do
      expect_batch_outcomes(runtime.batch(batch_items, options: { limits: { batch_items: 4 } }).items)
      expect(sent_requests).to eq([batch_request])
    end
  end

  it "raises the typed refusal when the batch request itself is refused" do
    fixture.control(response_hex: denied_hex(message: "too large")) do
      expect { runtime.batch(batch_items) }
        .to raise_error(Logifos::EngineError) { |e| expect(e.code).to eq("RESOURCE_LIMIT") }
    end
  end

  it "runs a batch parse then a batch render, keeping source order and per-item refusals" do
    fixture.control(responses_hex: order_responses) do
      expect_order_outcomes(runtime.render_many(three_sources, fonts: fonts, options: order_options))
      expect(sent_requests).to eq([parse_batch_request, render_batch_request])
    end
  end

  it "sends the requested source notation and output format" do
    fixture.control(responses_hex: notation_responses) do
      outcomes = runtime.render_many(["x + 1"], fonts: fonts, notation: :latex)

      expect(outcomes.map(&:ok?)).to eq([true])
      expect_notation_requests
    end
  end

  it "falls back per source when a chunk refuses a resource limit" do
    fixture.control(responses_hex: fallback_responses) do
      outcomes = runtime.render_many(three_sources, fonts: fonts)

      expect_fallback_outcomes(outcomes)
      expect(sent_requests.map { |request| request["items"].length }).to eq([3, 1, 1, 1, 1, 1])
    end
  end

  it "turns a single-source refusal into a failed outcome" do
    fixture.control(responses_hex: [denied_hex, denied_hex(message: "too large")].join(";")) do
      outcome = runtime.render_many(["<math/>"], fonts: fonts).fetch(0)

      expect(outcome).to have_attributes(ok?: false, result: nil)
      expect(outcome.error).to have_attributes(code: "RESOURCE_LIMIT", message: "too large")
    end
  end

  it "chunks sources at page size" do
    fixture.control(responses_hex: chunk_responses) do
      outcomes = runtime.render_many(Array.new(65) { "<math/>" }, fonts: fonts)

      expect([outcomes.length, outcomes.all?(&:ok?)]).to eq([65, true])
      expect(sent_requests.map { |request| request["items"].length }).to eq([64, 64, 1, 1])
    end
  end

  def mathjax_config
    Logifos::Config.from_hash(profile: "mathjax")
  end

  def mathjax_parse_reply
    reply_hex({ "model" => { "class" => "Math::Formula", "fields" => {} },
                "formula_contract" => contract })
  end

  def expect_mathjax_design_requests
    parse_request, render_request = sent_requests
    expect(parse_request["options"]).to eq({ "design" => { "version" => 1, "profile" => "mathjax" } })
    expect(render_request["options"]["design"]).to eq({ "version" => 1, "profile" => "mathjax" })
  end

  def mathjax_script
    "<math><msup><mi>x</mi><mn>2</mn></msup></math>"
  end

  it "passes the design block (the mathjax profile) to the batch parse and render" do
    fixture.control(responses_hex: notation_responses) do
      expect(runtime.render_many([mathjax_script], fonts: fonts, config: mathjax_config).map(&:ok?))
        .to eq([true])
      expect_mathjax_design_requests
    end
  end

  it "passes the resolved options to render_mathml's parse and render" do
    responses = [mathjax_parse_reply, reply_hex(rendered("<svg/>"))].join(";")
    fixture.control(responses_hex: responses) do
      expect(runtime.render_mathml(mathjax_script, fonts: fonts, config: mathjax_config)).to be_a(Logifos::SvgResult)
      expect_mathjax_design_requests
    end
  end

  it "sends nothing for an empty source list" do
    fixture.control do
      expect(runtime.render_many([], fonts: [])).to eq([])
      expect(sent_requests).to eq([])
    end
  end
end
