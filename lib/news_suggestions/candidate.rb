# frozen_string_literal: true

require 'date'

module NewsSuggestions
  # One article a news source returned, in a source-neutral shape.
  Candidate = Data.define(:url, :title, :snippet, :published_on, :source) do
    def self.from_h(attrs)
      attrs = attrs.to_h.transform_keys(&:to_sym)
      text = %i[url title snippet source].index_with { |key| attrs[key].to_s.strip }
      new(**text, published_on: to_date(attrs[:published_on]))
    end

    def self.to_date(value)
      # Date, DateTime and Time all answer to_date; a DateTime is a Date, so
      # converting it here drops the time of day before any day count.
      return value.to_date if value.respond_to?(:to_date) && !value.is_a?(String)

      Date.parse(value.to_s)
    rescue Date::Error
      nil
    end

    def url_key
      UrlKey.call(url)
    end
  end
end
