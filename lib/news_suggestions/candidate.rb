# frozen_string_literal: true

require 'date'

module NewsSuggestions
  # One article a news source returned, in a source-neutral shape.
  Candidate = Data.define(:url, :title, :snippet, :published_on, :source) do
    # Reads only the supported keys, as strings or symbols, and ignores the
    # rest, whatever their type.
    def self.from_h(attrs)
      attrs = attrs.to_h
      read = ->(key) { attrs.key?(key) ? attrs[key] : attrs[key.to_s] }
      text = %i[title snippet source].index_with { |key| Text.utf8(read.call(key)).strip }
      new(**text, url: UrlKey.clean(read.call(:url)),
                  published_on: to_date(read.call(:published_on)))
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
