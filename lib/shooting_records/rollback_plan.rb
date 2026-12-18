# frozen_string_literal: true

module ShootingRecords
  # Read-only list of the cases one import run created, split into cases nobody has
  # touched since and cases that gained later work. Later work is a case edit (even
  # a summary-only save), a changed, added or removed subject or link, an agency,
  # a comment or a follower. Only delete_untouched! deletes, and running it needs the
  # same approval as the import.
  class RollbackPlan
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
      @entries ||= Case.where(id: import_xids.keys).order(:id)
                       .select(:id, :title, 'cases.xmin::text AS row_xid')
                       .map { |kase| entry_for(kase) }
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
        @import_xids = nil
        entries.each { |entry| decide(entry, expected_ids.map(&:to_i), result) }
        raise ActiveRecord::Rollback unless write
      end
      result
    end

    def touched
      entries.reject(&:untouched?)
    end

    private

    # Locks the run's case rows first, then blocks new comments, followers, subjects,
    # links and agencies until the transaction ends, so the recheck can't go stale
    # before delete. Comments and follows lock their case row before inserting
    # (LocksParentCase), so both sides take the case row first and can't deadlock.
    def lock_for_delete
      Case.where(id: created_case_ids).order(:id).lock.pluck(:id)
      ActiveRecord::Base.connection.execute(
        'LOCK TABLE comments, follows, subjects, links, case_agencies IN SHARE MODE'
      )
    end

    def decide(entry, expected_ids, result)
      if entry.untouched? && expected_ids.include?(entry.case_id)
        Case.find(entry.case_id).destroy!
        result[:deleted] << entry.case_id
      else
        result[:refused] << entry.case_id
      end
    end

    # The import wrote each case, its subject, its link and its creation version in one
    # transaction, so all of them carry that transaction's ID (Postgres xmin). Any later
    # save gives a row a new xmin, however soon after the import it happens.
    def entry_for(kase)
      Entry.new(kase.id, kase.title, edit_count(kase, import_xids.fetch(kase.id)),
                kase.comments.count, kase.follows.count)
    end

    def edit_count(kase, import_xid)
      versions = kase.versions.where.not(event: 'create').count
      # A save that wrote a version also changed the row; count it once.
      [versions,
       versions.zero? && kase.row_xid != import_xid ? 1 : 0,
       changed_rows(kase.subjects, import_xid),
       changed_rows(kase.links, import_xid),
       kase.case_agencies.count].sum
    end

    # The import made exactly one subject and one link; anything else is later work.
    def changed_rows(relation, import_xid)
      xids = relation.pluck(Arel.sql('xmin::text'))
      xids.count { |xid| xid != import_xid } + (xids.size - 1).abs
    end

    # Only creations by this run: its own summary, and no signed-in user behind them.
    # Maps each case ID to the ID of the transaction that created it.
    def import_xids
      @import_xids ||= PaperTrail::Version.where(item_type: 'Case', event: 'create', whodunnit: nil,
                                                 comment: Importer.summary_for(@run_id))
                                          .pluck(:item_id, Arel.sql('xmin::text')).to_h
    end

    def created_case_ids
      import_xids.keys
    end
  end
end
