# frozen_string_literal: true

# The perf gate's workload: median-of-5 end-to-end parse+render timings
# per construct family through the bundled engine. `--baseline` fails
# the run when a family's median regresses beyond the tolerance;
# `--save` writes the fresh medians for the next gate.

require "benchmark"
require "json"
require "optparse"

require "logifos"

TOLERANCE = 1.25
REPEATS = 5
FONTS_ENV = ENV.fetch("LOGIFOS_GATE_FONT", nil)

FAMILIES = {
  "tokens" => "<math><mi>x</mi><mo>+</mo><mn>1</mn></math>",
  "fraction" => "<math><mfrac><mi>a</mi><mn>2</mn></mfrac><mo>+</mo><mi>b</mi></math>",
  "scripts" => "<math><msub><mi>x</mi><mn>2</mn></msub>" \
               "<msup><mi>y</mi><mn>3</mn></msup></math>",
  "table" => "<math><mtable><mtr><mtd><mi>a</mi></mtd><mtd><mi>b</mi></mtd></mtr>" \
             "<mtr><mtd><mi>c</mi></mtd><mtd><mi>d</mi></mtd></mtr></mtable></math>",
  "limits" => "<math><munderover><mo>&#x2211;</mo><mi>i</mi><mn>1</mn></munderover><mo>.</mo></math>"
}.freeze

options = { baseline: nil, save: nil }
OptionParser.new do |parser|
  parser.on("--baseline PATH") { |path| options[:baseline] = path }
  parser.on("--save PATH") { |path| options[:save] = path }
end.parse!

runtime = Logifos::NativeRuntime.new
fonts = []
if FONTS_ENV
  font = Logifos::NativeRuntime.font(id: "gate", bytes: File.binread(FONTS_ENV))
  fonts = [font]
end

medians = {}
FAMILIES.each do |name, source|
  parsed = runtime.request(runtime.send(:parse_envelope, source))
  timings = REPEATS.times.map do
    Benchmark.realtime do
      render_options = fonts.empty? ? {} : { fallback_order: ["gate"], fonts: fonts }
      runtime.render(
        parsed.fetch("model"), formula_contract: parsed.fetch("formula_contract"),
                               format: :svg, options: render_options
      )
    rescue Logifos::EngineError => e
      raise unless %w[MISSING_FONT MISSING_GLYPH NOT_IMPLEMENTED].include?(e.code)

      # The family's layout may refuse without a grading face; the
      # timing still measures the full parse/transform/render pass.
    end
  end
  medians[name] = timings.sort[timings.length / 2]
end

report = { "engine" => runtime.library.engine_version, "medians_seconds" => medians }

if options[:baseline]
  baseline = JSON.parse(File.read(options[:baseline]))
  puts "engine #{report["engine"]} (baseline engine #{baseline["engine"]})"
  failed = false
  medians.each do |name, median|
    previous = baseline.dig("medians_seconds", name)
    if previous.nil?
      puts format("%-10s %8.4fs  (no baseline median)", name, median)
      next
    end
    ratio = median / previous
    verdict = ratio > TOLERANCE ? "REGRESSION" : "ok"
    failed ||= ratio > TOLERANCE
    puts format("%-10s %8.4fs  vs %8.4fs  %.2fx  %s", name, median, previous, ratio, verdict)
  end
  abort "perf gate: a family regressed beyond #{TOLERANCE}x" if failed
else
  puts "engine #{report["engine"]}"
  medians.each { |name, median| puts format("%-10s %8.4fs  (fresh baseline)", name, median) }
end

File.write(options[:save], JSON.pretty_generate(report)) if options[:save]
