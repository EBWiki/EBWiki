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

    def keep_stored_value(attribute)
      stored = attribute_in_database(attribute)
      return unless BlankRichText.only_whitespace_edges_differ?(self[attribute], stored)

      self[attribute] = stored
    end
  end

  # Browsers submit CRLF line breaks, and AttributeSanitizer trims the value before this runs.
  # Neither is an edit, so both sides are compared without them.
  def self.only_whitespace_edges_differ?(submitted, stored)
    return false if submitted.nil? || stored.nil?

    submitted.gsub(/\r\n?/, "\n").strip == stored.gsub(/\r\n?/, "\n").strip
  end

  def self.blank?(html)
    fragment = visible_fragment(html)
    return false if fragment.css('img[src]').any? { |image| image['src'].strip.present? }

    # \p{Cf} covers characters that show nothing, such as a zero-width space.
    fragment.text.gsub(/[[:space:]\u00a0\p{Cf}]/, '').empty?
  end

  # What the case page will show: style and script contents are dropped, then the same
  # sanitizer as the view removes unsafe image sources.
  def self.visible_fragment(html)
    source = Nokogiri::HTML::DocumentFragment.parse(html.to_s)
    source.css('style, script').remove
    safe = ActionController::Base.helpers.sanitize(source.to_html)
    Nokogiri::HTML::DocumentFragment.parse(safe.to_s)
  end
  private_class_method :visible_fragment

  def clear_blank_rich_text(*attributes)
    include Preservation

    before_validation do
      next if @preserve_blank_rich_text

      attributes.flatten.each do |attribute|
        keep_stored_value(attribute)
        next if persisted? && !will_save_change_to_attribute?(attribute)

        value = self[attribute]
        self[attribute] = nil if !value.nil? && BlankRichText.blank?(value)
      end
    end
  end
end
