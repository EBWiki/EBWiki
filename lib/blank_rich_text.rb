# frozen_string_literal: true

# Stores rich-text attributes as nil when their markup holds no text and no
# image with a source, such as <div><br></div> from an emptied editor, so
# presence checks still apply.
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
  end

  def self.blank?(html)
    fragment = Nokogiri::HTML::DocumentFragment.parse(html.to_s)
    return false if fragment.css('img[src]').any? { |image| image['src'].strip.present? }

    fragment.text.gsub(/[[:space:]\u00a0]/, '').empty?
  end

  def clear_blank_rich_text(*attributes)
    include Preservation

    before_validation do
      next if @preserve_blank_rich_text

      attributes.flatten.each do |attribute|
        next if persisted? && !will_save_change_to_attribute?(attribute)

        value = self[attribute]
        self[attribute] = nil if !value.nil? && BlankRichText.blank?(value)
      end
    end
  end
end
