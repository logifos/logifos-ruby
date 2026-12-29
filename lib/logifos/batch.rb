# frozen_string_literal: true

require_relative "config"
require_relative "errors"
require_relative "results"

module Logifos
  # The batch op and the page-batched render helper, over the runtime's
  # transport: a batch parse (limits only — parse reads no fonts) then a batch
  # render under the shared options.
  module Batch
    RENDER_MANY_CHUNK = 64

    # Runs parse and render items under one shared options block. Each item
    # answers with its typed result or its typed refusal, in request order; a
    # refused item never stops the others.
    def batch(items, options: {})
      BatchResult.from_wire(request(envelope("batch", options).merge(items: items)))
    end

    # Parses and renders many sources in page-sized batches, in source order.
    # An outcome is the rendered SVG or the typed refusal of its source; a
    # refused source never stops the others. A chunk refused a resource limit
    # is retried per source.
    # rubocop:disable-next Metrics/ParameterLists
    def render_many(sources, fonts:, format: :svg, options: {}, config: nil, notation: :mathml)
      resolved = Config.resolve(options, config)
      parsing = parse_options_for(resolved, options)
      rendering = render_options(resolved, fonts)
      sources.each_slice(RENDER_MANY_CHUNK).flat_map do |chunk|
        chunk_outcomes(chunk, notation.to_s, format.to_s, parsing, rendering)
      end
    end

    private

    # The parse side of the shared options: the limits (parse reads no
    # fonts) and the design block, so the mathjax profile reads each source
    # in MathJax's display convention (rs#304).
    def parse_options_for(resolved, options)
      parse_options = {}
      parse_options[:limits] = options[:limits] if options.key?(:limits)
      design = resolved.key?(:design) ? resolved[:design] : resolved["design"]
      parse_options[:design] = design unless design.nil?
      parse_options
    end

    def chunk_outcomes(sources, notation, format, parse_options, rendering)
      render_chunk(sources, notation, format, parse_options, rendering)
    rescue EngineError => e
      raise unless e.code == "RESOURCE_LIMIT"

      sources.map { |source| single_source_outcome(source, notation, format, parse_options, rendering) }
    end

    def single_source_outcome(source, notation, format, parse_options, rendering)
      render_chunk([source], notation, format, parse_options, rendering).first
    rescue EngineError => e
      BatchOutcome.failure(e)
    end

    def render_chunk(sources, notation, format, parse_options, rendering)
      outcomes = Array.new(sources.length)
      parsed = batch(sources.map { |source| { op: "parse", format: notation, source: source } },
                     options: parse_options)
      render_indexes, render_items = render_items(parsed, outcomes, format)
      unless render_items.empty?
        batch(render_items, options: rendering).items.each_with_index do |outcome, position|
          outcomes[render_indexes[position]] = outcome
        end
      end
      outcomes
    end

    # The render items for the parsed outcomes, recording refusals in place.
    def render_items(parsed, outcomes, format)
      renderable, refused = parsed.items.each_with_index.partition { |outcome, _| outcome.ok? }
      refused.each { |outcome, index| outcomes[index] = outcome }
      indexes = renderable.map(&:last)
      [indexes, renderable.map { |outcome, _| render_item(outcome.result, format) }]
    end

    def render_item(result, format)
      raise ProtocolError, "a parse item did not return a formula" unless result.is_a?(ParsedFormula)

      { op: "render", formula: result.model, formula_contract: result.formula_contract.to_h, output: format }
    end
  end
end
