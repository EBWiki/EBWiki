# frozen_string_literal: true

require 'json'
require 'ordinary_blurb_tags'

# One-off cleanup for legacy HTML stored in cases.blurb before save-time stripping.
#
# Apply writes a JSON Lines change log (one {"id", "old_blurb", "new_blurb"}
# object per line) before it changes any row, and only changes a row whose
# blurb still matches the value that was scanned. It never writes over an
# existing log, and afterwards the log lists only the rows that changed.
# Restore reads that log and puts the old blurb back only where the row still
# holds the stripped value.
#
# Only ordinary formatting tags are removed (see OrdinaryBlurbTags). A blurb
# holding anything else, or whose cleaned text would be empty or could not be
# saved again in the app, is reported for an editor and left as it is.
module BlurbHtmlStripper
  # "<" directly followed by a tag name, or the start of a comment. Plain text
  # such as "2 < 3" or "<name@example.org>" does not match.
  TAG_PATTERN = %r{</?[a-z][a-z0-9-]*(?::[a-z][a-z0-9-]*)?(?=[\s/>])[^<>]*>|<!--}i

  class LogExistsError < StandardError; end

  Affected = Struct.new(:record, :original, :stripped, :problem, :cut, keyword_init: true)
  LogEntry = Struct.new(:id, :old_blurb, :new_blurb, keyword_init: true)

  # Reading and writing the change log that restore depends on.
  module ChangeLog
    # Creates the log and refuses to write over one from an earlier run.
    def write_log(entries, log_path)
      FileUtils.mkdir_p(File.dirname(log_path))
      File.open(log_path, 'wx') { |file| write_rows(file, entries) }
    rescue Errno::EEXIST
      raise LogExistsError,
            "#{log_path} already exists. Choose a new LOG path. Nothing was changed."
    end

    def replace_log(entries, log_path)
      partial = "#{log_path}.partial"
      File.open(partial, 'w') { |file| write_rows(file, entries) }
      File.rename(partial, log_path)
    end

    def write_rows(file, entries)
      entries.each do |entry|
        row = { id: entry.record.id, old_blurb: entry.original, new_blurb: entry.stripped }
        file.puts(row.to_json)
      end
      file.fsync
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
  end

  extend ChangeLog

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

    bare = OrdinaryBlurbTags.remove(blurb)
    return unusual_entry(this_case, blurb) unless bare

    text = plain_text(bare)
    stripped = text[0, Case::MAX_BLURB_CHARACTERS].rstrip
    cut = text.length > Case::MAX_BLURB_CHARACTERS

    Affected.new(record: this_case, original: blurb, stripped: stripped,
                 problem: problem_with(stripped), cut: cut)
  end

  def unusual_entry(this_case, blurb)
    Affected.new(record: this_case, original: blurb, cut: false,
                 problem: 'it holds more than ordinary formatting tags')
  end

  # Why a cleaned blurb must not be written, or nil when it is safe to write.
  def problem_with(stripped)
    return 'no text would be left' if stripped.blank?

    return 'the text left would still look like HTML' if stripped.match?(TAG_PATTERN)

    next_save_problem(stripped)
  end

  # The app strips tags again on every save. The cleaned text has to come
  # through that with the same words and still fit.
  def next_save_problem(stripped)
    saved = ActionController::Base.helpers.strip_tags(stripped).to_s
    return 'the next save in the app would remove words' if plain_text(saved) != stripped

    'the app could not save it again, too long once stored' if
      saved.length > Case::MAX_BLURB_CHARACTERS
  end

  # Text with no tags, on one line, with entities such as &amp; turned back
  # into characters so the length limit counts characters.
  def plain_text(text) = Nokogiri::HTML5.fragment(text).text.squish

  def report(affected)
    lines = ["Cases with HTML in blurb: #{affected.size}"]
    affected.each do |entry|
      record = entry.record
      lines << "#{record.id} #{record.slug}"
      lines << "  before: #{preview(entry.original)}"
      lines << outcome_line(entry)
    end
    lines.join("\n")
  end

  def outcome_line(entry)
    return "  left for an editor: #{entry.problem}" if entry.problem

    line = "  after:  #{preview(entry.stripped)}"
    line += " (cut to #{Case::MAX_BLURB_CHARACTERS} characters)" if entry.cut
    line
  end

  # Writes the change log to log_path, then strips each scanned row that has
  # not changed since the scan. Returns a summary line.
  def apply!(affected, log_path:)
    changeable, manual = affected.partition { |entry| entry.problem.nil? }
    updated = changeable.empty? ? 0 : strip_and_log(changeable, log_path)

    summarize(updated, changeable.size, manual.size, log_path)
  end

  def summarize(updated, changeable, manual, log_path)
    summary = "Updated #{pluralize_cases(updated)}. " \
              "Skipped #{pluralize_cases(changeable - updated)} changed since the scan."
    summary += " Left #{pluralize_cases(manual)} for an editor." if manual.positive?
    summary + (changeable.zero? ? ' No change log written.' : " Change log: #{log_path}")
  end

  # Returns how many rows changed.
  def strip_and_log(entries, log_path)
    write_log(entries, log_path)
    updated = entries.select { |entry| persist_stripped_blurb(entry).positive? }
    # Keep only the rows that changed, so restore cannot touch a skipped one.
    replace_log(updated, log_path) if updated.size < entries.size
    updated.size
  end

  def persist_stripped_blurb(entry)
    Case.where(id: entry.record.id, blurb: entry.original).update_all(blurb: entry.stripped)
  end

  def default_log_path
    stamp = Time.current.strftime('%Y%m%d%H%M%S')
    Rails.root.join("tmp/blurb_html_strip_#{stamp}.jsonl").to_s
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
