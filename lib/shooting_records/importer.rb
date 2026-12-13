# frozen_string_literal: true

require 'csv'

module ShootingRecords
  # Creates cases only for report rows a person marked `import` in the review
  # column. Each row is checked again first, so a case that exists now is skipped.
  # Never updates an existing record. All rows go in one transaction: any failure
  # rolls the whole run back.
  class Importer
    APPROVAL = 'import'
    EDIT_SUMMARY = 'Imported from a reviewed shooting records report (GKT-2152)'
    Outcome = Struct.new(:line, :name, :action, :detail)

    def initialize(report_text, write: false, today: Date.current)
      @report_text = report_text
      @write = write
      @today = today
    end

    def call
      outcomes = []
      ActiveRecord::Base.transaction(requires_new: true) do
        approved_rows.each { |row| outcomes << handle(row) }
        raise ActiveRecord::Rollback unless @write
      end
      outcomes
    end

    private

    def handle(row)
      record = Record.new(row, line: row['line'], today: @today)
      result = check(record)
      return skip(record, result) unless result.status == 'missing'

      kase = CaseBuilder.new(record).create!
      Outcome.new(record.line, record.name, @write ? 'created' : 'would create', "case #{kase.id}")
    end

    # Rebuilt for each row, so a case created earlier in this run counts as existing.
    def check(record)
      return Matcher::Result.new('invalid', [], record.errors.join('; ')) unless record.valid?

      Matcher.new(record, CaseIndex.build).call
    end

    def skip(record, result)
      Outcome.new(record.line, record.name, 'skipped', "#{result.status}: #{result.reason}")
    end

    def approved_rows
      CSV.parse(@report_text, headers: true).each_with_index.filter_map do |row, i|
        hash = row.to_h.transform_keys { |key| key.to_s.strip.downcase }
        hash.merge('line' => i + 2) if hash['review'].to_s.strip.casecmp?(APPROVAL)
      end
    end
  end
end
