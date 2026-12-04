# frozen_string_literal: true

# Stores rich-text attributes as nil when their markup holds no text, such as
# <div><br></div> from an emptied editor, so presence checks still apply.
module BlankRichText
  def self.blank?(html)
    ActionController::Base.helpers.strip_tags(html.to_s).gsub(/[[:space:]]|&nbsp;/, '').empty?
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
