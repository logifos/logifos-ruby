# frozen_string_literal: true

require "digest"

require_relative "errors"
require_relative "png"
require_relative "ractor_support"

module Logifos
  # The Formula contract identity a parse records and a render asserts: the
  # contract's origin, upstream revision, schema path and SHA-256.
  class ContractIdentity
    FIELDS = %w[origin revision schema_path sha256].freeze

    attr_reader :origin, :revision, :schema_path, :sha256

    def self.from_wire(hash)
      unless hash.is_a?(Hash) && hash.keys.sort == FIELDS && hash.values.all?(String)
        raise ProtocolError, "the contract identity is malformed"
      end

      new(**hash.transform_keys(&:to_sym))
    end

    def initialize(origin:, revision:, schema_path:, sha256:)
      @origin = RactorSupport.deep_freeze(origin)
      @revision = RactorSupport.deep_freeze(revision)
      @schema_path = RactorSupport.deep_freeze(schema_path)
      @sha256 = RactorSupport.deep_freeze(sha256)
      freeze
    end

    def to_h
      { origin: origin, revision: revision, schema_path: schema_path, sha256: sha256 }
    end

    def ==(other)
      other.is_a?(ContractIdentity) && to_h == other.to_h
    end
    alias eql? ==

    def hash
      [self.class, to_h].hash
    end
  end

  # The per-call resource ceilings the engine advertises, by name.
  class Limits
    NAMES = %i[
      request_bytes json_depth source_bytes tree_nodes tree_depth font_count
      font_bytes total_font_bytes response_bytes glyphs batch_items
    ].freeze

    attr_reader(*NAMES)

    def self.from_wire(hash)
      unless hash.is_a?(Hash) && hash.keys.sort == NAMES.map(&:to_s).sort && hash.values.all?(Integer)
        raise ProtocolError, "the limits are malformed"
      end

      new(**hash.transform_keys(&:to_sym))
    end

    # The eleven advertised limits are the wire surface.
    # rubocop:disable-next Metrics/MethodLength, Metrics/ParameterLists
    def initialize(request_bytes: nil, json_depth: nil, source_bytes: nil, tree_nodes: nil, tree_depth: nil,
                   font_count: nil, font_bytes: nil, total_font_bytes: nil, response_bytes: nil, glyphs: nil,
                   batch_items: nil)
      @request_bytes = request_bytes
      @json_depth = json_depth
      @source_bytes = source_bytes
      @tree_nodes = tree_nodes
      @tree_depth = tree_depth
      @font_count = font_count
      @font_bytes = font_bytes
      @total_font_bytes = total_font_bytes
      @response_bytes = response_bytes
      @glyphs = glyphs
      @batch_items = batch_items
      freeze
    end

    def to_h
      { request_bytes: request_bytes, json_depth: json_depth, source_bytes: source_bytes,
        tree_nodes: tree_nodes, tree_depth: tree_depth, font_count: font_count,
        font_bytes: font_bytes, total_font_bytes: total_font_bytes,
        response_bytes: response_bytes, glyphs: glyphs, batch_items: batch_items }
    end
  end

  # What the engine advertises: its operations, outputs, the pinned Formula
  # contract and the per-call limits.
  class Capabilities
    FIELDS = %w[
      kind abi_versions schema_versions implemented_operations outputs
      formula_contract syntax_contract limits
    ].freeze
    ARRAYS = %w[abi_versions schema_versions implemented_operations outputs].freeze

    attr_reader :kind, :abi_versions, :schema_versions, :implemented_operations, :outputs,
                :formula_contract, :syntax_contract, :limits

    def self.from_wire(hash)
      raise ProtocolError, "the capabilities result is malformed" unless shape?(hash)

      new(kind: hash["kind"], abi_versions: hash["abi_versions"], schema_versions: hash["schema_versions"],
          implemented_operations: hash["implemented_operations"], outputs: hash["outputs"],
          formula_contract: ContractIdentity.from_wire(hash["formula_contract"]),
          syntax_contract: syntax_contract(hash), limits: Limits.from_wire(hash["limits"]))
    end

    def self.shape?(hash)
      hash.is_a?(Hash) && hash.keys.sort == FIELDS.sort && hash["kind"] == "capabilities" && fields?(hash)
    end
    private_class_method :shape?

    def self.fields?(hash)
      ARRAYS.all? { |name| hash[name].is_a?(Array) } && identities?(hash)
    end
    private_class_method :fields?

    def self.identities?(hash)
      hash["formula_contract"].is_a?(Hash) && hash["limits"].is_a?(Hash) &&
        (hash["syntax_contract"].nil? || hash["syntax_contract"].is_a?(Hash))
    end
    private_class_method :identities?

    def self.syntax_contract(hash)
      hash["syntax_contract"] && ContractIdentity.from_wire(hash["syntax_contract"])
    end
    private_class_method :syntax_contract

    # The eight wire fields are the capability surface.
    # rubocop:disable-next Metrics/ParameterLists
    def initialize(kind:, abi_versions:, schema_versions:, implemented_operations:, outputs:,
                   formula_contract:, syntax_contract:, limits:)
      @kind = RactorSupport.deep_freeze(kind)
      @abi_versions = RactorSupport.deep_freeze(abi_versions)
      @schema_versions = RactorSupport.deep_freeze(schema_versions)
      @implemented_operations = RactorSupport.deep_freeze(implemented_operations)
      @outputs = RactorSupport.deep_freeze(outputs)
      @formula_contract = formula_contract
      @syntax_contract = syntax_contract
      @limits = limits
      freeze
    end
  end

  # The result of a parse: the Formula wire model and the contract it was
  # encoded against.
  class ParsedFormula
    attr_reader :model, :formula_contract

    def self.from_wire(hash)
      unless hash.is_a?(Hash) && hash.keys.sort == %w[formula_contract model] &&
             hash["model"].is_a?(Hash) && hash["formula_contract"].is_a?(Hash)
        raise ProtocolError, "the parse result is malformed"
      end

      new(model: hash["model"], formula_contract: ContractIdentity.from_wire(hash["formula_contract"]))
    end

    def initialize(model:, formula_contract:)
      @model = RactorSupport.deep_freeze(model)
      @formula_contract = formula_contract
      freeze
    end
  end

  # One face a render drew on, as the receipt names it (rs#267).
  class ReceiptFont
    FIELDS = %w[face_index id sha256].freeze

    attr_reader :id, :sha256, :face_index

    def self.from_wire(hash)
      unless hash.is_a?(Hash) && hash.keys.sort == FIELDS && hash["id"].is_a?(String) &&
             hash["sha256"].is_a?(String) && hash["face_index"].is_a?(Integer)
        raise ProtocolError, "the receipt font is malformed"
      end

      new(**hash.transform_keys(&:to_sym))
    end

    def initialize(id:, sha256:, face_index:)
      @id = RactorSupport.deep_freeze(id)
      @sha256 = RactorSupport.deep_freeze(sha256)
      @face_index = face_index
      freeze
    end

    def to_h
      { id: id, sha256: sha256, face_index: face_index }
    end

    def ==(other)
      other.is_a?(ReceiptFont) && to_h == other.to_h
    end
    alias eql? ==

    def hash
      [self.class, to_h].hash
    end
  end

  # The render receipt (rs#267): the SVG's SHA-256, the engine version, the
  # faces the layout drew on and the Formula contract identity.
  class Receipt
    FIELDS = %w[engine_version fonts formula_contract svg_sha256].freeze

    attr_reader :svg_sha256, :engine_version, :fonts, :formula_contract

    def self.from_wire(hash)
      raise ProtocolError, "the render receipt is malformed" unless wire?(hash)

      new(svg_sha256: hash["svg_sha256"], engine_version: hash["engine_version"],
          fonts: hash["fonts"].map { |font| ReceiptFont.from_wire(font) },
          formula_contract: ContractIdentity.from_wire(hash["formula_contract"]))
    end

    def self.wire?(hash)
      hash.is_a?(Hash) && hash.keys.sort == FIELDS && hash["svg_sha256"].is_a?(String) &&
        hash["engine_version"].is_a?(String) && hash["fonts"].is_a?(Array) &&
        hash["formula_contract"].is_a?(Hash)
    end
    private_class_method :wire?

    def initialize(svg_sha256:, engine_version:, fonts:, formula_contract:)
      @svg_sha256 = RactorSupport.deep_freeze(svg_sha256)
      @engine_version = RactorSupport.deep_freeze(engine_version)
      @fonts = RactorSupport.deep_freeze(fonts)
      @formula_contract = formula_contract
      freeze
    end

    def to_h
      { svg_sha256: svg_sha256, engine_version: engine_version,
        fonts: fonts.map(&:to_h), formula_contract: formula_contract.to_h }
    end

    # Whether the receipt names this document: the SHA-256 of the SVG's UTF-8
    # bytes equals `svg_sha256` (rs#267, #123). A changed byte fails; the
    # check needs no engine call.
    def verify?(svg)
      Digest::SHA256.hexdigest(svg) == svg_sha256
    end

    def ==(other)
      other.is_a?(Receipt) && to_h == other.to_h
    end
    alias eql? ==

    def hash
      [self.class, to_h].hash
    end
  end

  # The result of a render: the SVG document and its receipt (rs#267).
  class SvgResult
    FIELDS = %w[receipt svg].freeze

    attr_reader :svg, :receipt

    def self.from_wire(hash)
      unless hash.is_a?(Hash) && hash.keys.sort == FIELDS && hash["svg"].is_a?(String) &&
             hash["receipt"].is_a?(Hash)
        raise ProtocolError, "the render result is malformed"
      end

      new(hash["svg"], Receipt.from_wire(hash["receipt"]))
    end

    def initialize(svg, receipt)
      @svg = RactorSupport.deep_freeze(svg)
      @receipt = receipt
      freeze
    end

    def to_s
      svg
    end

    # Converts this render to PNG through the svgpng gem (claricle); see
    # Logifos::Png. `profile` is svgpng's profile (:width, :height, :scale,
    # :background).
    def to_png(profile: {})
      Png.render(svg, profile: profile)
    end
  end

  # One batch item's typed refusal: code, message, JSON path and stage.
  class ErrorDetails
    FIELDS = %w[code message path stage].freeze

    attr_reader :code, :message, :path, :stage

    def self.from_wire(hash)
      unless hash.is_a?(Hash) && hash.keys.sort == FIELDS && hash.values.all?(String)
        raise ProtocolError, "the error details are malformed"
      end

      new(**hash.transform_keys(&:to_sym))
    end

    def initialize(code:, message:, path:, stage:)
      @code = RactorSupport.deep_freeze(code)
      @message = RactorSupport.deep_freeze(message)
      @path = RactorSupport.deep_freeze(path)
      @stage = RactorSupport.deep_freeze(stage)
      freeze
    end
  end

  # One batch item's outcome: its typed result, or its typed refusal.
  class BatchOutcome
    attr_reader :result, :error

    def self.from_wire(hash)
      raise ProtocolError, "the batch outcome is malformed" unless hash.is_a?(Hash)
      return new(success: true, result: result_from_wire(hash["result"]), error: nil) if success?(hash)
      return refusal(hash["error"]) if refusal?(hash)

      raise ProtocolError, "the batch outcome is malformed"
    end

    # A failed outcome carrying an EngineError's details.
    def self.failure(error)
      new(success: false, result: nil,
          error: ErrorDetails.new(code: error.code, message: error.message, path: error.path, stage: error.stage))
    end

    def self.success?(hash)
      hash["ok"] == true && hash.keys.sort == %w[ok result]
    end
    private_class_method :success?

    def self.refusal?(hash)
      hash["ok"] == false && hash.keys.sort == %w[error ok]
    end
    private_class_method :refusal?

    def self.refusal(details)
      new(success: false, result: nil, error: ErrorDetails.from_wire(details))
    end
    private_class_method :refusal

    def self.result_from_wire(hash)
      raise ProtocolError, "the batch outcome is malformed" unless hash.is_a?(Hash)

      if hash.keys.sort == %w[receipt svg]
        SvgResult.from_wire(hash)
      elsif hash.keys.sort == %w[formula_contract model]
        ParsedFormula.from_wire(hash)
      else
        raise ProtocolError, "the batch outcome is malformed"
      end
    end
    private_class_method :result_from_wire

    def initialize(success:, result:, error:)
      @ok = success
      @result = result
      @error = error
      freeze
    end

    def ok?
      @ok
    end
  end

  # One outcome per batch item, in request order.
  class BatchResult
    attr_reader :items

    def self.from_wire(hash)
      unless hash.is_a?(Hash) && hash.keys == ["items"] && hash["items"].is_a?(Array)
        raise ProtocolError, "the batch result is malformed"
      end

      new(items: hash["items"].map { |item| BatchOutcome.from_wire(item) })
    end

    def initialize(items:)
      @items = RactorSupport.deep_freeze(items)
      freeze
    end
  end
end
