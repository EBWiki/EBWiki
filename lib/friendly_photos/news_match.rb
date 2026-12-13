# frozen_string_literal: true

require 'uri'
require_relative 'mugshot'
require_relative 'person_name'

module FriendlyPhotos
  # Decides whether a news or memorial page's lead image is likely of the
  # person, and flags images a reviewer must look at before any use.
  #
  # A news story's lead image is usually the scene, the police or a file
  # picture, so a headline that names the person isn't enough:
  #
  # high:   the image caption names the person, or the page is about them
  #         alone (a memorial or obituary page whose title starts with the
  #         name)
  # medium: the headline or summary names the person and the image isn't
  #         plainly a scene, police or stock picture
  # none:   anything else; #miss says why
  class NewsMatch
    Grade = Struct.new(:level, :reason, :booking, :scene, keyword_init: true) do
      def high?
        level == 'high'
      end

      def rank
        high? ? 0 : 1
      end
    end

    # Site artwork and stock pictures rather than a photo of anyone.
    NOT_A_PHOTO = /logo|placeholder|default|favicon|icon|sprite|blank|spacer|fallback|
                   share[-_]?image|social[-_]?share|generic|avatar[-_]?missing|no[-_]?image|
                   no[-_]?photo|filler|stock|thinkstock|getty|file[-_]?photos?|nameplate|
                   tile|patch|facebook|fb[-_]share|twitter[-_]card/ix
    # Pictures of the incident rather than of the person.
    STORY_PHOTO = /police|\bois\b|[-_]ois[-_.]|shooting|crash|scene|tape|cruiser|deputy|officer|
                   standoff|pursuit|sheriff|swat|squad|crime|lights|protest|rally|vigil|court|
                   gun|robbery|taser|\bchp\b|[-_]chp[-_.]|stabbing|freeway|highway|ambulance|
                   hospital|[-_]file[-_.]|bodycam|body[-_]cam|weapon|knife/ix
    # Words that point to a crime scene or injury picture. Reviewers check
    # these by eye; EBWiki doesn't show such pictures of people.
    SCENE = /\b(autopsy|crime[\s_-]?scene|blood\w*|injur\w*|wound\w*|corpse|dead[\s_-]?body|
             body[\s_-]bag|morgue|coroner)\b/ix
    # Title openings and words that mark a memorial or obituary page.
    MEMORIAL_PREFIX = /\A(rip|r\.i\.p\.?|in memory of|remembering|obituary:?)\s+/i
    MEMORIAL_WORDS = /\b(obituary|obituaries|memorial|age\s+\d+|funeral|legacy|tribute|
                      remembered|find\s+a\s+grave)\b|\(\d{4}/ix
    # Most words a memorial page's title has after the name ("- Site Name").
    MEMORIAL_TAIL = 2
    # Words that make a short title a news headline ("Jane Doe shot").
    HEADLINE_WORDS = /\A(shot|killed|kills|dies|died|dead|slain|arrested|charged|shooting|
                       police|officers?|cops?|tased|death|beaten|sues|lawsuit|video|says|
                       family|case|trial|verdict|update|identified|named)\z/ix

    def initialize(person)
      @person = person
    end

    def grade(page)
      return nil unless miss(page).nil?

      level, reason = level_for(page)
      Grade.new(level: level, reason: reason, booking: booking?(page), scene: scene?(page))
    end

    # Why a page gives no photo of the person, or nil when it does.
    def miss(page)
      return 'no_image' unless page.image?
      return 'site_or_stock_image' unless photo_address?(page.image_url)
      return nil if caption_names?(page) || about_person?(page)
      return 'name_not_in_headline' unless name.found_in?(page.lead_text)

      story_photo?(page.image_url) ? 'scene_or_police_image' : nil
    end

    private

    def name
      @person.name
    end

    def level_for(page)
      return ['high', 'image caption names the person'] if caption_names?(page)
      return ['high', 'page is about the person (memorial or obituary)'] if about_person?(page)

      ['medium', 'headline names the person; check the photo is of them']
    end

    def caption_names?(page)
      name.found_in?(page.image_alt.to_s)
    end

    # A memorial or obituary page: the title starts with the person's name
    # (after "RIP" or the like) and has little else, or memorial words. A
    # news headline that starts with the name ("Jane Doe shot by...") is not.
    def about_person?(page)
      title = page.title.to_s
      rest = title.sub(MEMORIAL_PREFIX, '')
      tail = after_name(PersonName.words(rest))
      return false if tail.nil?

      rest != title || short_tail?(tail) || title.match?(MEMORIAL_WORDS)
    end

    def short_tail?(tail)
      tail.size <= MEMORIAL_TAIL && tail.none? { |word| word.match?(HEADLINE_WORDS) }
    end

    # The title's words after the name, or nil when it doesn't start with it.
    def after_name(words)
      return nil unless words.first == name.first

      last = words.first(name.tokens.size + PersonName::MAX_GAP).rindex(name.last)
      last && words.drop(last + 1)
    end

    def photo_address?(address)
      path = URI(address).path.to_s
      !path.match?(NOT_A_PHOTO) && !path.match?(/\.(svg|gif|ico)\z/i)
    rescue URI::Error
      false
    end

    def story_photo?(address)
      URI(address).path.to_s.match?(STORY_PHOTO)
    rescue URI::Error
      true
    end

    def booking?(page)
      [page.image_alt, page.title, page.description, page.image_url].join(' ').match?(Mugshot::TEXT)
    end

    def scene?(page)
      [page.image_alt, page.image_url].join(' ').match?(SCENE)
    end
  end
end
