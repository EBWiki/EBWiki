# frozen_string_literal: true

module NewsSuggestions
  # Builds search phrases for a case. Each name is quoted so a search finds
  # the full name, and paired with the city, or with "police" when the case
  # has no city, to cut down on people who share the name.
  class QueryBuilder
    MAX_NAMES = 3

    def call(profile)
      context = profile.city.empty? ? 'police' : profile.city
      profile.names.first(MAX_NAMES).filter_map do |name|
        phrase = name.tr('"', ' ').squish
        %("#{phrase}" #{context}) unless phrase.empty?
      end
    end
  end
end
