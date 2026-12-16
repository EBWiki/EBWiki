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
require_relative 'news_suggestions/fetch_result'
require_relative 'news_suggestions/fetcher'
require_relative 'news_suggestions/sample_score'
require_relative 'news_suggestions/gdelt/request'
require_relative 'news_suggestions/gdelt/parser'
require_relative 'news_suggestions/gdelt/pacer'
require_relative 'news_suggestions/gdelt/retry_after'
require_relative 'news_suggestions/gdelt/http_syntax'
require_relative 'news_suggestions/gdelt/reply_tracker'
require_relative 'news_suggestions/gdelt/socket_limits'
require_relative 'news_suggestions/gdelt/framing'
require_relative 'news_suggestions/gdelt/strict_chunks'
require_relative 'news_suggestions/gdelt/handoff'
require_relative 'news_suggestions/gdelt/http_client'
require_relative 'news_suggestions/gdelt/source'

# Suggests news articles for an existing case so an editor can review them.
#
# It writes nothing. A Fetcher asks a news source (Gdelt::Source) about each
# search phrase and turns the replies into Candidates; the Ranker scores and
# ranks them; an editor decides whether a suggestion becomes a case link.
# Only Gdelt::HttpClient touches the network, and nothing here schedules it.
#
#   profile = NewsSuggestions::CaseProfile.from_case(kase)
#   report = NewsSuggestions::Fetcher.new(source: NewsSuggestions::Gdelt::Source.new)
#                                    .call(profile)
#   report.complete? # => false when a phrase was throttled or failed
#   NewsSuggestions::Ranker.new.call(profile, report.candidates) # => [Suggestion]
module NewsSuggestions
end
