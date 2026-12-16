# frozen_string_literal: true

# The case map caches every pin's title, city, coordinates and link (see Maps::CasePinSource).
# A change to any of those, or removing the case, drops that cache once the change commits,
# so the map never keeps showing a case that was removed or renamed.
module ExpiresCaseMapPins
  extend ActiveSupport::Concern

  PIN_ATTRIBUTES = %w[title slug city latitude longitude].freeze

  included do
    after_commit :expire_case_map_pins, if: :case_map_pin_changed?
  end

  private

  def case_map_pin_changed?
    destroyed? || saved_changes.keys.intersect?(PIN_ATTRIBUTES)
  end

  def expire_case_map_pins
    Maps::CasePinSource.expire
  end
end
