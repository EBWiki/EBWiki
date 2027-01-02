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
      :db_fix_proposed
    ) do
      def self.skipped(case_id:, avatar_column:, skipped_reason:)
        empty_keys = {
          copied_keys: [], missing_keys: [], regenerated_keys: [], db_fix_proposed: false
        }
        new(case_id:, avatar_column:, corrected_filename: nil, malformed: false,
            skipped_reason:, **empty_keys)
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
        [
          "Case avatar backfill (dry_run=#{dry_run}, fix_db=#{fix_db})",
          "cases scanned: #{results.size}",
          "would copy objects: #{results.sum { |r| r.copied_keys.size }}",
          "missing on source: #{results.sum { |r| r.missing_keys.size }}",
          "malformed paths: #{results.count(&:malformed)}"
        ]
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
