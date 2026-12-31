# frozen_string_literal: true

# Credit for a reviewed portrait reused from an openly licensed source,
# stored in the portrait_* columns and shown under the photo.
module PortraitCredit
  extend ActiveSupport::Concern

  def portrait_attribution
    FriendlyPhotos::Attribution.new(
      creator: portrait_creator,
      source_url: portrait_source_url,
      license: portrait_license,
      license_url: portrait_license_url
    )
  end

  def portrait_attribution=(attribution)
    attribution.to_h.each { |field, value| self["portrait_#{field}"] = value }
  end
end
