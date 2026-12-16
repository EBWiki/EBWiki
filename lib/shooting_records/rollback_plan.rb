# frozen_string_literal: true

module ShootingRecords
  # Read-only list of the cases one import run created, split into cases nobody has
  # touched since and cases that gained later work (edits, comments or followers).
  # It deletes nothing: deleting needs the same approval as the import.
  class RollbackPlan
    Entry = Struct.new(:case_id, :title, :edits, :comments, :follows) do
      def untouched?
        edits.zero? && comments.zero? && follows.zero?
      end
    end

    def initialize(run_id)
      @run_id = run_id
    end

    def entries
      @entries ||= Case.where(id: created_case_ids).order(:id).select(:id, :title).map do |kase|
        Entry.new(kase.id, kase.title, kase.versions.where.not(event: 'create').count,
                  kase.comments.count, kase.follows.count)
      end
    end

    def untouched
      entries.select(&:untouched?)
    end

    def touched
      entries.reject(&:untouched?)
    end

    private

    # Only creations by this run: its own summary, and no signed-in user behind them.
    def created_case_ids
      PaperTrail::Version.where(item_type: 'Case', event: 'create', whodunnit: nil,
                                comment: Importer.summary_for(@run_id)).pluck(:item_id)
    end
  end
end
