# frozen_string_literal: true

require "tempfile"
require "logifos/config"

RSpec.describe Logifos::Config do
  def write_yaml(content)
    Tempfile.new(["logifos-design", ".yml"]).tap do |file|
      file.write(content)
      file.close
    end
  end

  describe ".load" do
    let(:design_yaml) do
      <<~YAML
        version: 1
        math_constants:
          axis_height: 0.3
        spacing:
          scale: 1.5
        canvas:
          padding_px: 4
          background: "#ffffff"
        alt_text: mathml
      YAML
    end

    let(:expected_design) do
      {
        "version" => 1,
        "math_constants" => { "axis_height" => 0.3 },
        "spacing" => { "scale" => 1.5 },
        "canvas" => { "padding_px" => 4, "background" => "#ffffff" },
        "alt_text" => "mathml"
      }
    end

    it "reads the design block from a YAML file" do
      config = described_class.load(write_yaml(design_yaml).path)
      expect(config.to_h).to eq(expected_design)
    end

    it "treats an empty file as the empty design" do
      expect(described_class.load(write_yaml("").path).to_h).to eq("version" => 1)
    end
  end

  describe ".from_hash" do
    let(:surface) do
      {
        typography: { axis_height_em: 0.28 },
        script_scale_percent: 70,
        script_script_scale_percent: 50,
        structures: { fraction: { bar: false } }
      }
    end

    it "stringifies symbol keys" do
      config = described_class.from_hash(math_constants: { axis_height: 0.25 })
      expect(config.to_h).to eq("version" => 1, "math_constants" => { "axis_height" => 0.25 })
    end

    it "refuses an unknown top-level field by name" do
      expect { described_class.from_hash(typograpy: {}) }
        .to raise_error(Logifos::ConfigError, /unknown configuration field: "typograpy"/)
    end

    it "accepts every family of the design surface" do
      config = described_class.from_hash(surface)
      expect(config.to_h.keys).to include(*surface.keys.map(&:to_s))
    end

    it "refuses a non-mapping configuration" do
      expect { described_class.from_hash([1, 2]) }.to raise_error(Logifos::ConfigError, /must be a mapping/)
    end

    it "refuses an unsupported version" do
      expect { described_class.from_hash(version: 2) }
        .to raise_error(Logifos::ConfigError, /unsupported configuration version: 2/)
    end
  end

  describe "#to_h" do
    it "hands out a copy; the frozen design never changes under the caller" do
      config = described_class.from_hash(spacing: { scale: 2.0 })
      config.to_h["spacing"] = { "scale" => 9.0 }
      expect(config.to_h["spacing"]).to eq("scale" => 2.0)
    end

    it "hands out a deep copy: nested changes never reach the read-only design" do
      config = described_class.from_hash(spacing: { scale: 2.0 })
      config.to_h["spacing"]["scale"] = 9.0
      expect(config.to_h).to eq("version" => 1, "spacing" => { "scale" => 2.0 })
    end
  end

  describe "the profile preset" do
    it "accepts the mathjax profile and carries it verbatim" do
      config = described_class.from_hash(profile: "mathjax")
      expect(config.to_h).to eq("version" => 1, "profile" => "mathjax")
    end
  end

  describe "#to_options" do
    it "wraps the design as the render options carry it" do
      config = described_class.from_hash(spacing: { scale: 2.0 })
      expect(config.to_options).to eq(design: { "version" => 1, "spacing" => { "scale" => 2.0 } })
    end
  end

  describe ".resolve" do
    let(:base) { { font_size_px: 24.0 } }

    it "passes options through untouched without a config" do
      expect(described_class.resolve(base, nil)).to equal(base)
    end

    it "merges a Config into the options" do
      config = described_class.from_hash(spacing: { scale: 2.0 })
      expect(described_class.resolve(base, config)[:design]).to include("spacing" => { "scale" => 2.0 })
    end

    it "merges a Hash into the options" do
      merged = described_class.resolve(base, { "canvas" => { "padding_px" => 1 } })
      expect(merged[:design]).to include("canvas" => { "padding_px" => 1 })
    end

    it "merges a YAML path into the options" do
      file = write_yaml("canvas:\n  padding_px: 2\n")
      expect(described_class.resolve(base, file.path)[:design]).to include("canvas" => { "padding_px" => 2 })
    end

    it "never mutates the caller's options" do
      described_class.resolve(base, described_class.from_hash({}))
      expect(base).to eq(font_size_px: 24.0)
    end

    it "refuses a config beside an authored design in the options" do
      options = { design: { "version" => 1 } }
      expect { described_class.resolve(options, described_class.from_hash({})) }
        .to raise_error(ArgumentError, /not both/)
    end

    it "refuses an unsupported config argument" do
      expect { described_class.resolve({}, 42) }.to raise_error(ArgumentError, /must be a Logifos::Config/)
    end
  end
end
