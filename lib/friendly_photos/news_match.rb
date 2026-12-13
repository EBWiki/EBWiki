# frozen_string_literal: true

require_relative 'mugshot'

module FriendlyPhotos
  # Decides whether a news or memorial page's lead image is likely of the
  # person, and flags images a reviewer must look at before any use.
  #
  # high:   the person's name is in the headline, summary or image caption
  # medium: the name is only somewhere in the page text
  # nil:    no image, a logo or placeholder, or the name isn't on the page
  class NewsMatch
    Grade = Struct.new(:level, :reason, :booking, :scene, keyword_init: true) do
      def high?
        level == 'high'
      end

      def rank
        high? ? 0 : 1
      end
    end

    # Site artwork rather than a photo of anyone.
    NOT_A_PHOTO = /logo|placeholder|default|favicon|icon|sprite|blank|spacer|fallback|
                   share[-_]?image|social[-_]?share|generic|avatar[-_]?missing|no[-_]?image/ix
    # Words that point to a crime scene or injury picture. Reviewers check
    # these by eye; EBWiki doesn't show such pictures of people.
    SCENE = /\b(autopsy|crime[\s_-]?scene|blood\w*|injur\w*|wound\w*|corpse|dead[\s_-]?body|
             body[\s_-]bag|morgue|coroner)\b/ix

    def initialize(person)
      @person = person
    end

    def grade(page)
      return nil unless page.image? && photo_address?(page.image_url)

      level, reason = level_for(page)
      return nil if level.nil?

      Grade.new(level: level, reason: reason, booking: booking?(page), scene: scene?(page))
    end

    private

    def level_for(page)
      name = @person.name
      return ['high', 'name in headline, summary or caption'] if name.found_in?(page.lead_text)
      return ['medium', 'name only in page text'] if name.found_in?(page.body_text)

      nil
    end

    def photo_address?(address)
      path = URI(address).path.to_s
      !path.match?(NOT_A_PHOTO) && !path.match?(/\.(svg|gif|ico)\z/i)
    rescue URI::Error
      false
    end

    def booking?(page)
      [page.image_alt, page.title, page.description, page.image_url].join(' ').match?(Mugshot::TEXT)
    end

    def scene?(page)
      [page.image_alt, page.image_url].join(' ').match?(SCENE)
    end
  end
end
