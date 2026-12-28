# frozen_string_literal: true

require_relative "errors"
require_relative "ractor_support"

module Logifos
  # A PNG document converted from a logifos SVG through the svgpng gem
  # (github.com/claricle/svgpng): the decoded image at the viewport the SVG
  # declares, in CSS pixels, or at the profile's dimensions.
  class PngResult
    attr_reader :png, :width, :height

    def initialize(png:, width:, height:)
      @png = RactorSupport.deep_freeze(png)
      @width = width
      @height = height
      freeze
    end

    def to_s
      png
    end
  end

  # The PNG boundary of the gem. The engine emits SVG and refuses PNG; the
  # SVG converts to PNG through the svgpng gem (claricle), the explicit-input
  # SVG-to-PNG renderer. The gem is optional: `require "svgpng"` is lazy and
  # the caller adds `gem "svgpng"` to its bundle. A logifos SVG carries glyph
  # outlines as paths and no text, so no font input is passed; svgpng's
  # profile (`width`, `height`, `scale`, `background`) rides the call.
  module Png
    # Converts one SVG document (bytes or String) to a Logifos::PngResult.
    # `profile` is svgpng's profile hash: :width and :height in pixels, a
    # decimal-string :scale such as "4" for 72 px/em (the layout is 18 px/em),
    # or a :background colour.
    def self.render(svg, profile: {})
      wrapper = svgpng
      unless wrapper
        raise MissingDependencyError,
              'PNG rendering needs the svgpng gem (claricle): add `gem "svgpng"` to the Gemfile'
      end

      result = wrapper.render(svg.to_s.b, profile: profile, fonts: {}, fallback_fonts: [])
      PngResult.new(png: result.png_bytes, width: result.width, height: result.height)
    end

    def self.svgpng
      require "svgpng"
      Svgpng
    rescue LoadError
      nil
    end
    private_class_method :svgpng
  end
end
