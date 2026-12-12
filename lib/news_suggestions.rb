# frozen_string_literal: true

require_relative 'news_suggestions/text'
require_relative 'news_suggestions/state_codes'
require_relative 'news_suggestions/letter_case'
require_relative 'news_suggestions/city_state'
require_relative 'news_suggestions/mentions'
require_relative 'news_suggestions/url_key'
require_relative 'news_suggestions/case_profile'
require_relative 'news_suggestions/candidate'
require_relative 'news_suggestions/query_builder'
require_relative 'news_suggestions/scorer'
require_relative 'news_suggestions/ranker'

# Suggests news articles for an existing case so an editor can review them.
#
# This module only matches and ranks. It makes no network calls and writes
# nothing: a fetcher turns a news source's results into Candidates, and an
# editor decides whether a suggestion becomes one of the case's links.
#
#   profile = NewsSuggestions::CaseProfile.from_case(kase)
#   NewsSuggestions::QueryBuilder.new.call(profile) # => search phrases
#   NewsSuggestions::Ranker.new.call(profile, candidates) # => [Suggestion]
module NewsSuggestions
end
