# frozen_string_literal: true

require 'json'
require_relative 'case_record'

module FriendlyPhotos
  # Writes and reads case records as JSON lines. Each line starts with a
  # fixed marker so the records can be picked out of a deploy log that also
  # holds other output.
  class CaseExport
    MARKER = 'EBWIKI_CASE'
    DONE_MARKER = 'EBWIKI_CASES_DONE'

    def self.line(record)
      "#{MARKER}\t#{JSON.generate(record.to_h)}"
    end

    def self.done_line(count)
      "#{DONE_MARKER}\t#{count}"
    end

    # Returns the case records found in text, ignoring any other lines and
    # keeping only the first copy of each case (logs can repeat a line).
    def self.parse(text, source:)
      seen = {}
      text.each_line do |raw|
        payload = raw.split("#{MARKER}\t", 2)[1]
        next if payload.nil?

        record = CaseRecord.from_h(JSON.parse(payload.strip), source: source)
        seen[record.case_id] ||= record
      rescue JSON::ParserError
        next
      end
      seen.values
    end

    # Reads one export file as UTF-8. Warns on err when the file says it
    # holds more or fewer cases than were read (a cut-off log).
    def self.read_file(path, source:, err:)
      text = File.read(path, encoding: Encoding::UTF_8)
      records = parse(text, source: source)
      expected = expected_count(text)
      if expected && expected != records.size
        err.puts("warning: #{source} export says #{expected} cases, read #{records.size}")
      end
      records
    end

    # The count the export printed when it finished, or nil if it never did.
    def self.expected_count(text)
      text.each_line do |raw|
        value = raw.split("#{DONE_MARKER}\t", 2)[1]
        return Integer(value.strip, 10) if value
      end
      nil
    end
  end
end
