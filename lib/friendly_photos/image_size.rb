# frozen_string_literal: true

module FriendlyPhotos
  # An image's width and height in pixels, and what its shape says about it.
  # A photo of a person is close to square or upright; a strip much wider
  # than it is tall is a logo, a banner or an ad, and a landscape picture on
  # a news story is usually the scene rather than the person.
  class ImageSize
    # Wider than 5:2, or taller than 2:5: a banner, logo strip or ad.
    BANNER_RATIO = 2.5
    # Either side shorter than this: an icon or a button.
    SMALLEST_SIDE = 64
    # 3:2 and wider: a landscape picture.
    WIDE_RATIO = 1.5

    attr_reader :width, :height

    def initialize(width, height)
      unless [width, height].all? { |side| side.is_a?(Integer) && side.positive? }
        raise ArgumentError, "image sides must be positive whole numbers, got #{width}x#{height}"
      end

      @width = width
      @height = height
    end

    def ratio
      width.fdiv(height)
    end

    def banner?
      ratio >= BANNER_RATIO || ratio <= 1 / BANNER_RATIO || [width, height].min < SMALLEST_SIDE
    end

    def wide?
      ratio >= WIDE_RATIO
    end

    def ==(other)
      other.is_a?(ImageSize) && [width, height] == [other.width, other.height]
    end
    alias eql? ==

    def hash
      [width, height].hash
    end

    def to_s
      "#{width}x#{height}"
    end
  end
end
