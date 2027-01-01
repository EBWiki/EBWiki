# frozen_string_literal: true

require 'uri'
require_relative 'source_policy'

module FriendlyPhotos
  module Mugshot
    # "mugshot", "mug shot", "mug-shot" and "mug_shot" (Commons file names);
    # the lookbehind keeps words such as "smug shot" out. Custody words count
    # only when they name the photo itself ("inmate photo", "jail intake
    # photo"), so captions such as "arrested at a protest" stay unflagged.
    TEXT = /
      (?<![a-z])mug[\s_-]*shot
      | booking[\s_-]*(?:photo|picture|image)
      | (?<![a-z])(?:inmate|prisoner|jail|prison|custody|intake)
        [\s_-]+(?:(?:booking|intake|id)[\s_-]+)?(?:photo|picture|image|portrait)
    /ix

    def self.likely?(hit)
      hit.likely_mugshot || marked?(hit) || SourcePolicy.excluded_hit?(hit)
    end

    def self.marked?(hit)
      [hit.title, hit.description, hit.author].join(' ').match?(TEXT) || file_name(hit).match?(TEXT)
    end

    def self.file_name(hit)
      name = hit.image_url.to_s.sub(/[?#].*\z/m, '').split('/').last.to_s
      URI.decode_www_form_component(name).scrub
    rescue ArgumentError
      name
    end
    private_class_method :file_name
  end
end
