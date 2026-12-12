# frozen_string_literal: true

# Stores rich-text attributes as nil when their markup holds no text and no
# image, such as <div><br></div> from an emptied editor, so presence checks
# still apply.
module BlankRichText
  SUBSTANTIVE_TAG = /\A(?:img|table|video|audio|iframe)\z/i

  def self.blank?(html)
    markup = html.to_s
    return true if markup.blank?

    fragment = Nokogiri::HTML.fragment(markup)
    return false if fragment.elements.any? { |node| node.name.match?(SUBSTANTIVE_TAG) }

    ActionController::Base.helpers.strip_tags(markup).gsub(/[[:space:]]|&nbsp;/, '').empty?
  end

  def clear_blank_rich_text(*attributes)
    attributes = attributes.flatten

    before_validation do
      attributes.each do |attribute|
        value = self[attribute]
        self[attribute] = nil if !value.nil? && BlankRichText.blank?(value)
      end
    end

    before_validation(on: :update) do
      RichTextLegacy.restore_stripped_from_database(self, *attributes)
    end
  end
end