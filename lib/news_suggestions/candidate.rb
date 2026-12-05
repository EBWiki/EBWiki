# frozen_string_literal: true

require 'date'

module NewsSuggestions
  # One article a news source returned, in a source-neutral shape.
  Candidate = Data.define(:url, :title, :snippet, :published_on, :source) do
    def self.from_h(attrs)
      attrs = attrs.to_h.transform_keys(&:to_sym)
      new(
        url: attrs[:url].to_s.strip,
        title: attrs[:title].to_s.strip,
        snippet: attrs[:snippet].to_s.strip,
        published_on: to_date(attrs[:published_on]),
        source: attrs[:source].to_s.strip
      )
    end

    def self.to_date(value)
      return value if value.is_a?(Date)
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
