# frozen_string_literal: true

module EBWiki
  class CaseAvatarBackfill
    Result = Data.define(
      :case_id,
      :avatar_column,
      :corrected_filename,
      :malformed,
      :skipped_reason,
      :copied_keys,
      :missing_keys,
      :regenerated_keys,
      :db_fix_proposed,
      :errors
    ) do
      def self.skipped(case_id:, avatar_column:, skipped_reason:)
        empty_payload(case_id:, avatar_column:, skipped_reason:, malformed: false,
                      corrected_filename: nil)
      end

      def self.errored(case_id:, avatar_column:, message:)
        empty_payload(case_id:, avatar_column:, skipped_reason: "error: #{message}",
                      malformed: false, corrected_filename: nil)
      end

      def self.empty_payload(case_id:, avatar_column:, skipped_reason:, malformed:,
                             corrected_filename:)
        new(
          case_id:, avatar_column:, corrected_filename:, malformed:, skipped_reason:,
          db_fix_proposed: false, copied_keys: [], missing_keys: [], regenerated_keys: [],
          errors: []
        )
      end
    end

    Report = Data.define(:results, :dry_run, :fix_db) do
      def to_text
        lines = summary_lines
        append_malformed_samples(lines)
        lines.join("\n")
      end

      private

      def summary_lines
        header = "Case avatar backfill (dry_run=#{dry_run}, fix_db=#{fix_db})"
        copy_verb = dry_run ? 'would copy' : 'copied'
        [header, *summary_counts(copy_verb)]
      end

      def summary_counts(copy_verb)
        [
          "cases scanned: #{results.size}",
          "#{copy_verb} objects: #{tally(:copied_keys)}",
          "missing on source: #{tally(:missing_keys)}",
          "malformed paths: #{results.count(&:malformed)}",
          "copy errors: #{tally(:errors)}"
        ]
      end

      def tally(field)
        results.sum { |row| row.public_send(field).size }
      end

      def append_malformed_samples(lines)
        malformed = results.select(&:malformed)
        malformed.first(20).each do |row|
          lines << malformed_line(row)
        end
        lines << '  ...' if malformed.size > 20
      end

      def malformed_line(row)
        from = row.avatar_column.inspect
        to = row.corrected_filename.inspect
        "  case #{row.case_id}: #{from} -> #{to}"
      end
    end
  end
end
