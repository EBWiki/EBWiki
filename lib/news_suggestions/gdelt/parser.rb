# frozen_string_literal: true

require 'json'

module NewsSuggestions
  module Gdelt
    # Turns the body of a GDELT DOC 2.0 article-list reply into Candidates.
    #
    # Only `articles[].url` and `title` are read; every other key
    # is optional and ignored. An article without a web address or a title is
    # skipped. GDELT answers a search with no results with the body `{}`, not
    # `{"articles": []}`, so an empty object means none.
    # Raises Parser::Error for anything else: a body that is not JSON, JSON
    # that is not an object, an `articles` value that is not a list, or an
    # object with other keys but no `articles` (an error reply, say), or a
    # list that has entries but no usable article. Those must never be read
    # as a search that found nothing.
    class Parser
      class Error < StandardError; end

      SOURCE = 'gdelt'

      def call(body)
        data = parse(body)
        return [] if data.empty?

        articles = data['articles']
        raise Error, 'expected an articles list' unless articles.is_a?(Array)

        candidates = articles.filter_map { |article| candidate(article) }
        raise Error, 'no usable articles' if !articles.empty? && candidates.empty?

        candidates
      end

      private

      # JSON's own error can quote the reply, so neither its message nor the
      # error itself (as the cause) is kept.
      def parse(body)
        data = JSON.parse(body.to_s)
        raise Error, 'expected a JSON object' unless data.is_a?(Hash)

        data
      rescue JSON::ParserError
        raise Error, 'not JSON', cause: nil
      end

      def candidate(article)
        return unless article.is_a?(Hash)

        found = Candidate.from_h(url: article['url'], title: article['title'], snippet: '',
                                 published_on: nil, source: SOURCE)
        found unless found.url_key.nil? || found.title.empty?
      end
    end
  end
end
