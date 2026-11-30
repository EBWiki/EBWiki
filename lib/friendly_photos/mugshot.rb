# frozen_string_literal: true

require_relative 'source_policy'

module FriendlyPhotos
  module Mugshot
    TEXT = /mugshot|booking.?photo|jail|inmate|arrest|sheriff/i

    def self.likely?(hit)
      hit.likely_mugshot || marked?(hit) || SourcePolicy.excluded_hit?(hit)
    end

    def self.marked?(hit)
      [hit.title, hit.description, hit.author].join(' ').match?(TEXT)
    end
  end
end
