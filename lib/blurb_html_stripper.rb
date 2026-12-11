# frozen_string_literal: true

require 'cgi'
require 'json'

# One-off cleanup for legacy HTML stored in cases.blurb before save-time stripping.
#
# Apply writes a JSON Lines change log (one {"id", "old_blurb", "new_blurb"}
# object per line) before it changes any row, and only changes a row whose
# blurb still matches the value that was scanned. Restore reads that log and
# puts the old blurb back only where the row still holds the stripped value,
# so later edits by editors are never overwritten in either direction.
module BlurbHtmlStripper
  TAG_PATTERN = /<[^>]+>/

  Affected = Struct.new(:record, :original, :stripped, keyword_init: true)
  LogEntry = Struct.new(:id, :old_blurb, :new_blurb, keyword_init: true)

  module_function

  def preview(text)
    snippet = text.to_s.gsub(/\s+/, ' ').strip
    snippet.length <= 80 ? snippet : "#{snippet[0, 77]}..."
  end

  def affected_cases
    Case.find_each.filter_map { |this_case| affected_entry(this_case) }
  end

  def affected_entry(this_case)
    blurb = this_case.blurb
    return if blurb.blank?
    return unless blurb.match?(TAG_PATTERN)

    stripped = strip_blurb(blurb)
    return if stripped.blank?

    Affected.new(
      record: this_case,
      original: blurb,
      stripped: stripped
    )
  end

  def strip_blurb(blurb)
    stripped = CGI.unescapeHTML(ActionController::Base.helpers.strip_tags(blurb).to_s)
    return if stripped.blank?

    max = Case::MAX_BLURB_CHARACTERS
    stripped.length > max ? stripped[0, max] : stripped
  end

  def report(affected)
    lines = ["Cases with HTML in blurb: #{affected.size}"]
    affected.each do |entry|
      record = entry.record
      lines << "#{record.id} #{record.slug}"
      lines << "  before: #{preview(entry.original)}"
      lines << "  after:  #{preview(entry.stripped)}"
    end
    lines.join("\n")
  end

  # Writes the change log to log_path, then strips each scanned row that has
  # not changed since the scan. Returns a summary line.
  def apply!(affected, log_path:)
    write_log(affected, log_path)
    updated = affected.sum { |entry| persist_stripped_blurb(entry) }
    skipped = affected.size - updated
    "Updated #{pluralize_cases(updated)}. Skipped #{pluralize_cases(skipped)} " \
      "changed since the scan. Change log: #{log_path}"
  end

  def persist_stripped_blurb(entry)
    Case.where(id: entry.record.id, blurb: entry.original).update_all(blurb: entry.stripped)
  end

  def default_log_path
    stamp = Time.current.strftime('%Y%m%d%H%M%S')
    Rails.root.join("tmp/blurb_html_strip_#{stamp}.jsonl").to_s
  end

  def write_log(affected, log_path)
    FileUtils.mkdir_p(File.dirname(log_path))
    File.open(log_path, 'w') do |file|
      affected.each do |entry|
        row = { id: entry.record.id, old_blurb: entry.original, new_blurb: entry.stripped }
        file.puts(row.to_json)
      end
      file.fsync
    end
  end

  def read_log(log_path)
    File.foreach(log_path).filter_map do |line|
      next if line.strip.empty?

      data = JSON.parse(line)
      LogEntry.new(
        id: data.fetch('id'),
        old_blurb: data.fetch('old_blurb'),
        new_blurb: data.fetch('new_blurb')
      )
    end
  end

  def restore_report(entries)
    lines = ["Cases in change log: #{entries.size}"]
    entries.each { |entry| lines << "#{entry.id}  restore: #{preview(entry.old_blurb)}" }
    lines.join("\n")
  end

  # Puts old blurbs back for rows that still hold the stripped value.
  # Returns a summary line.
  def restore!(entries)
    restored = entries.sum do |entry|
      Case.where(id: entry.id, blurb: entry.new_blurb).update_all(blurb: entry.old_blurb)
    end
    skipped = entries.size - restored
    "Restored #{pluralize_cases(restored)}. " \
      "Skipped #{pluralize_cases(skipped)} changed since the cleanup."
  end

  def pluralize_cases(count)
    "#{count} #{count == 1 ? 'case' : 'cases'}"
  end
end
