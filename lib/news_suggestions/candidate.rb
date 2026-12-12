# frozen_string_literal: true

require 'date'

module NewsSuggestions
  # One article a news source returned, in a source-neutral shape.
  Candidate = Data.define(:url, :title, :snippet, :published_on, :source) do
    def self.from_h(attrs)
      attrs = attrs.to_h.transform_keys(&:to_sym)
      text = %i[title snippet source].index_with { |key| Text.utf8(attrs[key]).strip }
      new(**text, url: clean_url(attrs[:url]), published_on: to_date(attrs[:published_on]))
    end

    # An address with broken bytes cannot be trusted to point anywhere, so it
    # becomes blank and the ranker skips the article.
    def self.clean_url(value)
      url = value.to_s.dup.force_encoding(Encoding::UTF_8)
      url.valid_encoding? ? url.strip : ''
    end

    def self.to_date(value)
      # Date, DateTime and Time all answer to_date; a DateTime is a Date, so
      # converting it here drops the time of day before any day count.
      return value.to_date if value.respond_to?(:to_date) && !value.is_a?(String)

      text = value.to_s
      parts = Date._parse(text)
      return nil unless complete_date?(parts)

      Date.parse(text)
    rescue ArgumentError
      nil
    end

    def self.complete_date?(parts)
      parts.values_at(:year, :mon, :mday).all? ||
        parts.values_at(:year, :yday).all? ||
        parts.values_at(:cwyear, :cweek, :cwday).all?
    end

    def url_key
      UrlKey.call(url)
    end
  end
end
