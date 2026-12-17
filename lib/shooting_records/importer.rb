# frozen_string_literal: true

require 'csv'
require 'securerandom'

module ShootingRecords
  # Creates cases only for report rows a person marked `import` whose report status
  # is `missing`. Each row is checked again first, so a case that exists now is
  # skipped. Never updates an existing record. All rows go in one transaction:
  # any failure rolls the whole run back. A Postgres advisory lock held for that
  # transaction stops two imports from deciding and inserting at the same time.
  class Importer
    APPROVAL = 'import'
    EDIT_SUMMARY = 'Imported from a reviewed shooting records report (GKT-2152)'
    LOCK_KEY = 2_152_001
    Outcome = Struct.new(:line, :name, :action, :detail, :case_id)

    attr_reader :run_id

    def self.summary_for(run_id)
      "#{EDIT_SUMMARY}, run #{run_id}"
    end

    def initialize(report_text, write: false, today: Date.current, run_id: nil)
      @report_text = report_text
      @write = write
      @today = today
      @run_id = run_id || "#{Time.current.utc.strftime('%Y%m%dT%H%M%SZ')}-#{SecureRandom.hex(4)}"
    end

    def call
      outcomes = []
      ActiveRecord::Base.transaction(requires_new: true) do
        ActiveRecord::Base.connection.execute("SELECT pg_advisory_xact_lock(#{LOCK_KEY})")
        approved_rows.each { |row| outcomes << handle(row) }
        raise ActiveRecord::Rollback unless @write
      end
      outcomes
    end

    private

    def handle(row)
      record = Record.new(row, line: row['line'], today: @today)
      result = check(record, row['status'])
      return skip(record, result) unless result.status == 'missing'

      kase = CaseBuilder.new(record, summary: self.class.summary_for(run_id)).create!
      Outcome.new(record.line, record.name, @write ? 'created' : 'would create',
                  "case #{kase.id}", kase.id)
    end

    # The index is rebuilt for each row, so a case created earlier in this run counts
    # as existing.
    def check(record, report_status)
      unless report_status == 'missing'
        return Matcher::Result.new('skipped', [], "report status is #{report_status.inspect}")
      end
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
