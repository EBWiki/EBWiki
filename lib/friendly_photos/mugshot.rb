# frozen_string_literal: true

require_relative 'source_policy'

module FriendlyPhotos
  module Mugshot
    # "mugshot", "mug shot", "mug-shot" and "mug_shot" (Commons file names);
    # the lookbehind keeps words such as "smug shot" out.
    TEXT = /(?<![a-z])mug[\s_-]*shot|booking.?photo/i

    def self.likely?(hit)
      hit.likely_mugshot || marked?(hit) || SourcePolicy.excluded_hit?(hit)
    end

    def self.marked?(hit)
      [hit.title, hit.description, hit.author].join(' ').match?(TEXT)
    end
  end
end
