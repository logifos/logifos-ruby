# frozen_string_literal: true

# `digest/sha2` is required eagerly: `Digest::SHA256`'s const_missing would
# require it lazily inside a Ractor, which Ruby 3.2 and 3.3 forbid.
require "digest/sha2"
require "json"
require_relative "batch"
require_relative "config"
require_relative "native_library"
require_relative "response"
require_relative "results"

module Logifos
  # A per-library context for the versioned JSON facade; it owns no font state.
  class NativeRuntime
    include Batch

    BUFFER_V1 = 1
    JSON_V1 = 2
    RENDER = 4

    attr_reader :library

    # The gem ships the engine two ways, as parsanol-ruby does: platform
    # gems carry the MRI extension (lib/logifos/<ruby version>/) and the
    # portable cdylib (lib/logifos/native/) for the ffi tier; a source-gem
    # install compiles the extension. library_path keeps working for an
    # external engine.
    def self.bundled_library_path(lib: File.expand_path("..", __dir__))
      NativeLibrary.locate_library(lib) or raise LibraryError, "no bundled engine library in this gem"
    end

    # library_path selects an external engine explicitly; otherwise the MRI
    # extension serves when it loaded, else the vendored cdylib.
    def initialize(library_path: nil, required_features: BUFFER_V1 | JSON_V1)
      required = required_features | BUFFER_V1 | JSON_V1
      @library = if library_path
                   NativeLibrary.new(library_path: library_path, required_features: required)
                 elsif Native.available?
                   NativeLibrary.new(required_features: required)
                 else
                   bundled = NativeRuntime.bundled_library_path
                   NativeLibrary.new(library_path: bundled, required_features: required, located: true)
                 end
    end

    def request(message)
      request_bytes(JSON.generate(message))
    end

    def request_bytes(bytes)
      Response.decode(library.exchange(bytes))
    end

    def negotiate(options: {})
      Capabilities.from_wire(request(envelope("negotiate", options)))
    end

    def parse(mathml, options: {})
      ParsedFormula.from_wire(request(parse_envelope(mathml, options)))
    end

    # Parses a LaTeX source document through plurimath's conversion boundary
    # into the same Formula wire model the MathML parse returns.
    def parse_latex(latex, options: {})
      ParsedFormula.from_wire(request(parse_envelope(latex, options, format: "latex")))
    end

    def render(formula_model, formula_contract:, format: :svg, options: {}, config: nil)
      contract = formula_contract.is_a?(ContractIdentity) ? formula_contract.to_h : formula_contract
      SvgResult.from_wire(
        request(envelope("render", Config.resolve(options, config)).merge(
                  formula: formula_model, formula_contract: contract, output: format.to_s
                ))
      )
    end

    # Renders a MathML source document end to end: the engine parses it into
    # its wire model, then renders that model with the caller's fonts. The
    # contract returned by the parse — the engine's own — is the contract the
    # render asserts, so caller and artifact always agree.
    def render_mathml(mathml, fonts:, format: :svg, options: {}, config: nil)
      resolved = Config.resolve(options, config)
      parsed = parse(mathml, options: parse_options_for(resolved, options))
      render(
        parsed.model,
        formula_contract: parsed.formula_contract,
        format: format,
        options: render_options(resolved, fonts)
      )
    end

    # Renders a LaTeX source document end to end: the parse converts it
    # through plurimath's boundary, then renders the model under the contract
    # the parse returned with the caller's fonts.
    def render_latex(latex, fonts:, format: :svg, options: {}, config: nil)
      resolved = Config.resolve(options, config)
      parsed = parse_latex(latex, options: parse_options_for(resolved, options))
      render(
        parsed.model,
        formula_contract: parsed.formula_contract,
        format: format,
        options: render_options(resolved, fonts)
      )
    end

    # Encodes supplied bytes without loading a font or asserting its validity.
    # The returned payload hash is deep-frozen and Ractor-shareable: encode a
    # font once and hand the same object to any Ractor.
    def self.font(id:, bytes:, face_index: 0)
      raise ArgumentError, "font bytes must be a String" unless bytes.is_a?(String)

      bytes = bytes.b
      RactorSupport.deep_freeze({ id: id, sha256: Digest::SHA256.hexdigest(bytes),
                                  bytes_base64: [bytes].pack("m0"), face_index: face_index })
    end

    private

    def parse_envelope(source, options, format: "mathml")
      envelope("parse", options).merge(format: format, source: source.to_s)
    end

    def render_options(options, fonts)
      order = options.fetch(:fallback_order) { fonts.map { |font| font[:id] } }
      options.merge(fonts: fonts, fallback_order: order)
    end

    def envelope(operation, options)
      { abi_version: 1, schema_version: 1, op: operation, options: options }
    end
  end
end
