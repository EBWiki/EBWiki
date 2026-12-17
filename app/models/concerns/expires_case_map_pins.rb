# frozen_string_literal: true

# The case map caches every pin's title, city, coordinates and link (see Maps::CasePinSource).
# A change to any of those, or removing the case, drops that cache once the change commits,
# so the map never keeps showing a case that was removed or renamed.
#
# Each save notes whether it touched a pin field, because by commit time saved_changes holds
# only the last save: a title change followed by an unrelated save in the same transaction
# would otherwise look like no pin change at all. The note is cleared after the commit or
# rollback it belongs to.
module ExpiresCaseMapPins
  extend ActiveSupport::Concern

  PIN_ATTRIBUTES = %w[title slug city latitude longitude].freeze

  included do
    after_save :note_case_map_pin_change
    after_commit :expire_case_map_pins_if_changed
    after_rollback :forget_case_map_pin_change
  end

  private

  def note_case_map_pin_change
    @case_map_pin_changed = true if saved_changes.keys.intersect?(PIN_ATTRIBUTES)
  end

  def case_map_pin_changed?
    destroyed? || @case_map_pin_changed == true
  end

  # One callback both checks and clears the note, so it works whatever order Rails runs
  # commit callbacks in.
  def expire_case_map_pins_if_changed
    Maps::CasePinSource.expire if case_map_pin_changed?
  ensure
    forget_case_map_pin_change
  end

  def forget_case_map_pin_change
    @case_map_pin_changed = false
  end
end
