# frozen_string_literal: true

require 'json'

module NewsSuggestions
  module Gdelt
    # Turns the body of a GDELT DOC 2.0 article-list reply into Candidates.
    #
    # Only `articles[].url`, `title` and `seendate` are read; every other key
    # is optional and ignored. An article without a web address or a title is
    # skipped. GDELT answers a search with no results with the body `{}`, not
    # `{"articles": []}`, so an empty object means none.
    # Raises Parser::Error for anything else: a body that is not JSON, JSON
    # that is not an object, an `articles` value that is not a list, or an
    # object with other keys but no `articles` (an error reply, say). Those
    # must never be read as a search that found nothing.
    class Parser
      class Error < StandardError; end

      SOURCE = 'gdelt'
      # GDELT's seen date, as in 20261212T101500Z (UTC).
      SEEN_DATE = /\A(?<year>\d{4})(?<mon>\d{2})(?<day>\d{2})T\d{6}Z\z/

      def call(body)
        data = parse(body)
        return [] if data.empty?

        articles = data['articles']
        raise Error, 'expected an articles list' unless articles.is_a?(Array)

        articles.filter_map { |article| candidate(article) }
      end

      private

      # JSON's own error message can quote the reply, so it is not kept.
      def parse(body)
        data = JSON.parse(body.to_s)
        raise Error, 'expected a JSON object' unless data.is_a?(Hash)

        data
      rescue JSON::ParserError
        raise Error, 'not JSON'
      end

      def candidate(article)
        return unless article.is_a?(Hash)

        found = Candidate.from_h(url: article['url'], title: article['title'], snippet: '',
                                 published_on: seen_on(article['seendate']), source: SOURCE)
        found unless found.url_key.nil? || found.title.empty?
      end

      # A seen date in GDELT's form becomes a Date. Anything else is left for
      # Candidate to read, which keeps an unreadable value empty.
      def seen_on(value)
        match = SEEN_DATE.match(value.to_s)
        return value unless match

        Date.new(match[:year].to_i, match[:mon].to_i, match[:day].to_i)
      rescue Date::Error
        nil
      end
    end
  end
end
