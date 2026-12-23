# frozen_string_literal: true

require_relative 'image_size'

module FriendlyPhotos
  # The picture EBWiki shows on a case page: a square SIDE pixels across,
  # cut from the middle of the uploaded photo (AvatarUploader's
  # large_avatar version, resize_to_fill [250, 250]). Every photo we submit
  # becomes this one size. A photo with either side shorter than SIDE would
  # have to be blown up to fill it, so it comes out blurred and is refused.
  module SiteAvatar
    SIDE = 250

    module_function

    # size: an ImageSize. True when the photo fills the square without
    # being enlarged.
    def fits?(size)
      size.width >= SIDE && size.height >= SIDE
    end

    # A short note for reports and contact sheets.
    def note(size)
      return 'no size' unless size
      return "#{size} cut to #{SIDE}x#{SIDE}" if fits?(size)

      "#{size}, too small for the #{SIDE}x#{SIDE} case photo"
    end
  end
end
