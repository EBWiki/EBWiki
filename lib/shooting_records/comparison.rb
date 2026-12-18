# frozen_string_literal: true

require 'csv'

module ShootingRecords
  # Read-only comparison of a supplied CSV against EBWiki. Produces one report
  # row per input row: existing, ambiguous, invalid or missing.
  class Comparison
    REPORT_COLUMNS = [*Record::COLUMNS, 'status', 'case_ids', 'reason', 'review'].freeze

    def initialize(csv_text, today: Date.current)
      @csv_text = csv_text
      @today = today
    end

    def rows
      @rows ||= ActiveRecord::Base.while_preventing_writes { build_rows }
    end

    def counts
      rows.pluck('status').tally
    end

    def to_csv
      CSV.generate do |csv|
        csv << REPORT_COLUMNS
        rows.each { |row| csv << REPORT_COLUMNS.map { |column| inert(row[column]) } }
      end
    end

    # Prefixes an apostrophe so a spreadsheet shows a formula-like cell as text.
    # Such rows are already invalid, so the importer never reads these values back.
    def inert(value)
      value.is_a?(String) && value.match?(Record::FORMULA_START) ? "'#{value}" : value
    end

    private

    def build_rows
      index = CaseIndex.build
      seen = Hash.new(0)
      records.map do |record|
        result = classify(record, index, seen)
        record.to_h.merge('status' => result.status, 'case_ids' => result.case_ids.join(' '),
                          'reason' => result.reason, 'review' => '')
      end
    end

    def classify(record, index, seen)
      return Matcher::Result.new('invalid', [], record.errors.join('; ')) unless record.valid?

      key = [record.normalized_name, record.date]
      seen[key] += 1
      return Matcher::Result.new('invalid', [], 'repeats an earlier row') if seen[key] > 1

      Matcher.new(record, index).call
    end

    def records
      CSV.parse(@csv_text, headers: true).each_with_index.map do |row, i|
        values = row.to_h.transform_keys { |key| key.to_s.strip.downcase }
        Record.new(values, line: i + 2, today: @today)
      end
    end
  end
end
