# frozen_string_literal: true

# Stores rich-text attributes as nil when their markup holds no visible text and
# no image with a source, such as <div><br></div> from an emptied editor, so
# presence checks still apply. A submission that differs from the stored HTML
# only in line endings keeps the stored HTML, because browsers send every line
# break as CRLF.
module BlankRichText
  # Allows historical version restores to save legacy markup-only HTML without
  # weakening blank-HTML validation on normal edits.
  module Preservation
    def preserving_blank_rich_text
      previous = @preserve_blank_rich_text
      @preserve_blank_rich_text = true
      yield
    ensure
      @preserve_blank_rich_text = previous
    end

    private

    def keep_stored_line_endings(attribute)
      stored = attribute_in_database(attribute)
      return unless BlankRichText.only_line_endings_differ?(self[attribute], stored)

      self[attribute] = stored
    end
  end

  def self.only_line_endings_differ?(submitted, stored)
    return false if submitted.nil? || stored.nil?

    submitted.gsub(/\r\n?/, "\n") == stored.gsub(/\r\n?/, "\n")
  end

  def self.blank?(html)
    fragment = Nokogiri::HTML::DocumentFragment.parse(html.to_s)
    return false if fragment.css('img[src]').any? { |image| image['src'].strip.present? }

    # \p{Cf} covers characters that show nothing, such as a zero-width space.
    fragment.text.gsub(/[[:space:]\u00a0\p{Cf}]/, '').empty?
  end

  def clear_blank_rich_text(*attributes)
    include Preservation

    before_validation do
      next if @preserve_blank_rich_text

      attributes.flatten.each do |attribute|
        keep_stored_line_endings(attribute)
        next if persisted? && !will_save_change_to_attribute?(attribute)

        value = self[attribute]
        self[attribute] = nil if !value.nil? && BlankRichText.blank?(value)
      end
    end
  end
end
