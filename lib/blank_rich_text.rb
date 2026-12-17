# frozen_string_literal: true

# Stores rich-text attributes as nil when their markup holds no text and no
# image with a source, such as <div><br></div> from an emptied editor, so
# presence checks still apply.
module BlankRichText
  def self.blank?(html)
    fragment = Nokogiri::HTML::DocumentFragment.parse(html.to_s)
    return false if fragment.css('img[src]').any? { |image| image['src'].strip.present? }

    fragment.text.gsub(/[[:space:]\u00a0]/, '').empty?
  end

  def clear_blank_rich_text(*attributes)
    before_validation do
      attributes.flatten.each do |attribute|
        value = self[attribute]
        self[attribute] = nil if !value.nil? && BlankRichText.blank?(value)
      end
    end
  end
end
