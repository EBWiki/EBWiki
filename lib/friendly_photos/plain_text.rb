# frozen_string_literal: true

module FriendlyPhotos
  module PlainText
    TAGS = /<[^>]*>/

    def self.strip(value)
      value.to_s.gsub(TAGS, ' ').gsub(/\s+/, ' ').strip
    end
  end
end
