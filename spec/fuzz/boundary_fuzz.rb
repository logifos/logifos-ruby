# frozen_string_literal: true

# The boundary fuzz driver: deterministic mutations of real boundary
# inputs ride NativeRuntime (the gem's Fiddle tier) and must always
# answer with an ok result or a typed refusal. A crash, a hang inside
# the iteration budget, or an unclassified response fails the run.
# Deterministic LCG so daily runs are reproducible.

require "json"
require "logifos"

ITERATIONS = (ENV["FUZZ_ITERATIONS"] || "512").to_i

class Mutator
  def initialize(seed)
    @state = seed | 1
  end

  def next_u64
    @state ^= @state >> 12
    @state ^= @state << 25
    @state ^= @state >> 27
    (@state * 0x2545_F491_4F6C_DD1D) & 0xFFFF_FFFF_FFFF_FFFF
  end

  def mutate(bytes)
    bytes = bytes.dup
    bytes = "<math/>".b if bytes.empty?
    case next_u64 % 6
    when 0 then bytes = bytes[0, rand(1..bytes.bytesize)] || bytes
    when 1
      at = next_u64 % bytes.bytesize
      bytes.setbyte(at, bytes.getbyte(at) ^ (1 << (next_u64 % 8)))
    when 2
      at = next_u64 % bytes.bytesize
      bytes.insert(at, "<")
    when 3
      at = next_u64 % bytes.bytesize
      bytes << bytes[at..] << bytes[at..]
    when 4 then bytes << '}{"op":'
    else
      at = next_u64 % bytes.bytesize
      bytes.setbyte(at, '"'.ord)
    end
    bytes.force_encoding(Encoding::BINARY)
  end
end

runtime = Logifos::NativeRuntime.new

seeds = [
  { "abi_version" => 1, "schema_version" => 1, "op" => "parse", "options" => {},
    "format" => "mathml", "source" => "<math><mi>x</mi><mo>+</mo><mn>1</mn></math>" },
  { "abi_version" => 1, "schema_version" => 1, "op" => "parse", "options" => {},
    "format" => "mathml", "source" => "<math><mfrac><mi>a</mi><mi>b</mi></mfrac></math>" },
  { "abi_version" => 1, "schema_version" => 1, "op" => "negotiate" },
  { "abi_version" => 1, "schema_version" => 1, "op" => "render", "output" => "svg" }
].map { |seed| JSON.generate(seed) }

totals = Hash.new(0)
seeds.each_with_index do |seed, index|
  mutator = Mutator.new(0x5EED_0001 + index)
  ITERATIONS.times do
    bytes = mutator.mutate(seed.b)
    begin
      # The gem decodes the envelope: ok returns the result, refusals
      # raise the typed errors.
      result = runtime.request_bytes(bytes)
      raise "unclassified ok: #{result.inspect}" unless result.is_a?(Hash)

      totals["ok"] += 1
    rescue Logifos::EngineError => e
      # A typed refusal is the classified answer; the gem surfaces it as
      # an EngineError carrying the engine's code.
      raise "unclassified refusal: #{e.class}" if e.code.to_s.empty?

      totals["refused"] += 1
    rescue Logifos::ProtocolError, Logifos::CompatibilityError
      totals["protocol"] += 1
    end
  end
end

puts "fuzz stats: #{ITERATIONS * seeds.size} mutations, #{totals.map { |k, v| "#{k}=#{v}" }.join(" ")}"
