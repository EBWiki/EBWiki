# frozen_string_literal: true

module ShootingRecords
  # Read-only list of the cases one import run created, split into cases nobody has
  # touched since and cases that gained later work. Later work is a case edit (even
  # a summary-only save), a changed, added or removed subject or link, an agency,
  # a comment or a follower. It deletes nothing: deleting needs the same approval
  # as the import.
  class RollbackPlan
    # Saves made while the import ran land within this window of the case's creation.
    IMPORT_WINDOW = 1.minute

    Entry = Struct.new(:case_id, :title, :edits, :comments, :follows) do
      def untouched?
        edits.zero? && comments.zero? && follows.zero?
      end
    end

    # Every run that created cases, with how many: { run_id => count }.
    def self.runs
      prefix = "#{Importer::EDIT_SUMMARY}, run "
      PaperTrail::Version.where(item_type: 'Case', event: 'create', whodunnit: nil)
                         .where('comment LIKE ?', "#{prefix}%").group(:comment).count
                         .transform_keys { |comment| comment.delete_prefix(prefix) }
    end

    def initialize(run_id)
      @run_id = run_id
    end

    def entries
      @entries ||= Case.where(id: created_case_ids).order(:id)
                       .select(:id, :title, :created_at, :updated_at).map do |kase|
        Entry.new(kase.id, kase.title, edit_count(kase), kase.comments.count, kase.follows.count)
      end
    end

    def untouched
      entries.select(&:untouched?)
    end

    # Deletes the cases of this run that are still untouched and that the operator
    # listed in expected_ids (the run file), rechecking each one under locks first.
    # A case that gained later work since the plan was read is refused, not deleted.
    # Nothing is saved unless write is true.
    def delete_untouched!(expected_ids:, write: false)
      result = { deleted: [], refused: [] }
      ActiveRecord::Base.transaction(requires_new: true) do
        lock_for_delete
        @entries = nil
        entries.each { |entry| decide(entry, expected_ids.map(&:to_i), result) }
        raise ActiveRecord::Rollback unless write
      end
      result
    end

    def touched
      entries.reject(&:untouched?)
    end

    private

    # Holds the run's case rows and blocks new comments, followers, subjects, links and
    # agencies until the transaction ends, so the recheck can't go stale before delete.
    def lock_for_delete
      ActiveRecord::Base.connection.execute(
        'LOCK TABLE comments, follows, subjects, links, case_agencies IN SHARE MODE'
      )
      Case.where(id: created_case_ids).order(:id).lock.pluck(:id)
    end

    def decide(entry, expected_ids, result)
      if entry.untouched? && expected_ids.include?(entry.case_id)
        Case.find(entry.case_id).destroy!
        result[:deleted] << entry.case_id
      else
        result[:refused] << entry.case_id
      end
    end

    def edit_count(kase)
      after = kase.created_at + IMPORT_WINDOW
      [kase.versions.where.not(event: 'create').count,
       kase.updated_at > after ? 1 : 0,
       changed_rows(kase.subjects, after),
       changed_rows(kase.links, after),
       kase.case_agencies.count].sum
    end

    # The import made exactly one subject and one link; anything else is later work.
    def changed_rows(relation, after)
      relation.where('updated_at > ?', after).count + (relation.count - 1).abs
    end

    # Only creations by this run: its own summary, and no signed-in user behind them.
    def created_case_ids
      PaperTrail::Version.where(item_type: 'Case', event: 'create', whodunnit: nil,
                                comment: Importer.summary_for(@run_id)).pluck(:item_id)
    end
  end
end
