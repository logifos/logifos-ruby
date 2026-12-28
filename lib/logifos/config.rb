# frozen_string_literal: true

require "yaml"
require_relative "errors"
require_relative "ractor_support"

module Logifos
  # A render configuration: the design block of a render request, authored as
  # a YAML file or a Hash. The engine owns the validation of every name and
  # value inside it (a typed refusal with the field's path); this class owns
  # the file format and the closed set of top-level fields.
  #
  #   design = Logifos::Config.load("design.yml")
  #   Logifos.render(model, formula_contract: contract, config: design)
  class Config
    # The closed set of the engine's design surface. The engine owns the
    # validation of every name and value inside a field; this set only names
    # the fields that exist, so a typo refuses here instead of travelling.
    KEYS = %w[
      version math_constants typography script_scale_percent
      script_script_scale_percent spacing structures canvas alt_text profile
    ].freeze

    attr_reader :design

    # Reads a YAML file; an empty file is the empty design.
    def self.load(path)
      new(YAML.safe_load_file(path) || {})
    end

    def self.from_hash(hash)
      new(hash)
    end

    # Accepts a Hash (symbol or string keys) or anything YAML parsed to a map.
    def initialize(hash)
      raise ConfigError, "the configuration must be a mapping (a YAML file or a Hash)" unless hash.is_a?(Hash)

      @design = stringify(hash)
      check_fields!
      check_version!
      @design["version"] = 1
      RactorSupport.deep_freeze(@design)
      freeze
    end

    # A deep copy of the design: every nested Hash, Array and String is
    # fresh, so a caller can change its copy without touching the Config's
    # read-only design.
    def to_h
      deep_dup(@design)
    end

    def to_options
      { design: to_h }
    end

    # Merges a configuration into render options: `config` is a Config, a
    # Hash, or the path to a YAML file. An authored `design` inside the
    # options together with a configuration is a conflict, never an override.
    def self.resolve(options, config)
      return options if config.nil?

      config = coerce(config)
      if options.key?(:design) || options.key?("design")
        raise ArgumentError, "pass either a config or options[:design], not both"
      end

      options.merge(design: config.to_h)
    end

    def self.coerce(config)
      case config
      when Config then config
      when Hash then new(config)
      when String then load(config)
      else raise ArgumentError, "config must be a Logifos::Config, a Hash or a YAML path"
      end
    end

    private

    def deep_dup(value)
      case value
      when Hash then value.to_h { |key, item| [key, deep_dup(item)] }
      when Array then value.map { |item| deep_dup(item) }
      when String then value.dup
      else value
      end
    end

    # Stringifies keys at every depth, so a Hash-authored configuration and a
    # YAML-authored one produce the same design.
    def stringify(value)
      case value
      when Hash then value.each_with_object({}) { |(key, item), out| out[key.to_s] = stringify(item) }
      when Array then value.map { |item| stringify(item) }
      else value
      end
    end

    def check_fields!
      unknown = @design.keys - KEYS
      return if unknown.empty?

      raise ConfigError, "unknown configuration field: #{unknown.first.inspect}"
    end

    def check_version!
      version = @design.fetch("version", 1)
      return if version == 1

      raise ConfigError, "unsupported configuration version: #{version.inspect}"
    end
  end
end
