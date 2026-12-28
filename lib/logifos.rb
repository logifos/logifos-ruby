# frozen_string_literal: true

require_relative "logifos/version"
require_relative "logifos/ractor_support"
require_relative "logifos/config"
require_relative "logifos/errors"
require_relative "logifos/png"
require_relative "logifos/results"
require_relative "logifos/native"
require_relative "logifos/native_runtime"
require_relative "logifos/context"

# The module-level API is a thin facade over a Context: each Ractor keeps its
# own default Context (Logifos.context), and every operation accepts an
# explicit context: to use another one.
module Logifos
  # The default Context of the current Ractor. Created on first use, kept
  # in the per-Ractor store; nothing crosses a Ractor boundary.
  def self.context
    RactorSupport.fetch(:context) { Context.new }
  end

  # Negotiates the engine capabilities through the context.
  def self.negotiate(options: {}, context: nil)
    (context || self.context).negotiate(options: options)
  end

  # Parses a MathML document through the context.
  def self.parse(mathml, options: {}, context: nil)
    (context || self.context).parse(mathml, options: options)
  end

  # Parses a LaTeX source document through the context.
  def self.parse_latex(latex, options: {}, context: nil)
    (context || self.context).parse_latex(latex, options: options)
  end

  # Renders through the context; library_path builds a fresh Context bound to
  # an external engine instead. config carries a render configuration (a
  # Logifos::Config, a Hash, or the path to a YAML file) into the request's
  # design block.
  # rubocop:disable-next Metrics/ParameterLists
  def self.render(formula_model, formula_contract:, library_path: nil, format: :svg, options: {},
                  config: nil, context: nil)
    raise ArgumentError, "choose context or library_path" if context && library_path

    target = context || (library_path ? Context.new(library_path: library_path) : self.context)
    target.render(
      formula_model, formula_contract: formula_contract, format: format,
                     options: Config.resolve(options, config)
    )
  end

  # Parses a MathML document and renders it through the context.
  # rubocop:disable-next Metrics/ParameterLists
  def self.render_mathml(mathml, fonts:, format: :svg, options: {}, config: nil, context: nil)
    (context || self.context).render_mathml(
      mathml, fonts: fonts, format: format, options: options, config: config
    )
  end

  # Parses a LaTeX source document and renders it through the context.
  # rubocop:disable-next Metrics/ParameterLists
  def self.render_latex(latex, fonts:, format: :svg, options: {}, config: nil, context: nil)
    (context || self.context).render_latex(
      latex, fonts: fonts, format: format, options: options, config: config
    )
  end

  # Runs parse and render items under one shared options block through the context.
  def self.batch(items, options: {}, context: nil)
    (context || self.context).batch(items, options: options)
  end

  # Parses and renders many sources in batches through the context.
  # rubocop:disable-next Metrics/ParameterLists
  def self.render_many(sources, fonts:, format: :svg, options: {}, config: nil, notation: :mathml,
                       context: nil)
    (context || self.context).render_many(
      sources, fonts: fonts, format: format, options: options, config: config, notation: notation
    )
  end
end
