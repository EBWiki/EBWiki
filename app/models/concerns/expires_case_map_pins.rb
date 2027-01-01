# frozen_string_literal: true

# The case map caches every pin's title, city, coordinates and link (see Maps::CasePinSource).
# A change to any of those, or removing the case, drops that cache once the change commits,
# so the map never keeps showing a case that was removed or renamed.
#
# Each save or destroy that touches the map registers the expiry on the transaction it ran in,
# rather than checking saved_changes at commit time. By then saved_changes holds only the last
# save, and an instance flag cannot tell which savepoint a change belongs to. A transaction
# callback follows the change: it moves to the outer transaction when a savepoint commits, is
# dropped only with the savepoint that made the change, and runs once the outermost
# transaction commits.
#
# The expiry runs after the change has committed, so a cache that cannot be written, such as a
# full or read-only file cache, must not fail the request: the editor would see an error for a
# change that was saved, and might make it again. The error is reported instead, and the map's
# fingerprint check removes the stale pins within a minute.
module ExpiresCaseMapPins
  extend ActiveSupport::Concern

  PIN_ATTRIBUTES = %w[title slug city latitude longitude date state_id].freeze

  included do
    after_save :expire_case_map_pins_on_commit, if: :case_map_pin_saved?
    after_destroy :expire_case_map_pins_on_commit
  end

  private

  def case_map_pin_saved?
    saved_changes.keys.intersect?(PIN_ATTRIBUTES)
  end

  def expire_case_map_pins_on_commit
    self.class.current_transaction.after_commit do
      Rails.error.handle(severity: :warning, context: { case_id: id }) { Maps::CasePinSource.expire }
      Rails.error.handle(severity: :warning, context: { case_id: id }) do
        expire_public_case_points_cache
      end
    end
  end

  def expire_public_case_points_cache
    prefix = MapsHelper::PUBLIC_CASE_POINTS_CACHE_PREFIX
    Rails.cache.delete("#{prefix}/coarse")
    Rails.cache.delete("#{prefix}/exact")
  end
end
