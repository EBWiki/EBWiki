# frozen_string_literal: true

require 'uri'
require_relative 'mugshot'
require_relative 'person_name'
require_relative 'news_patterns'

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
  #         plainly a scene, police or stock picture; or a sure match whose
  #         picture is wide (a news photo) or named like a scene
  # none:   anything else; #miss says why
  #
  # The image's size, when known, sharpens this: a banner-shaped image is
  # a logo or an ad and gives no photo at all.
  class NewsMatch
    Grade = Struct.new(:level, :reason, :booking, :scene, keyword_init: true) do
      def high?
        level == 'high'
      end

      def rank
        high? ? 0 : 1
      end
    end

    include NewsPatterns

    WIDE_CAPTION = 'caption names the person on a wide picture, usually the scene; check the photo'
    SCENE_MEMORIAL = "memorial page's picture is named like a scene; check it is of the person"

    def initialize(person)
      @person = person
    end

    # size: the image's ImageSize, or nil when unknown
    def grade(page, size: nil)
      return nil unless miss(page, size: size).nil?

      level, reason = level_for(page, size)
      Grade.new(level: level, reason: reason, booking: booking?(page), scene: scene?(page))
    end

    # Why a page gives no photo of the person, or nil when it does.
    def miss(page, size: nil)
      unusable = image_miss(page, size)
      return unusable if unusable
      return nil if caption_names?(page) || about_person?(page)
      return 'name_not_in_headline' unless name.found_in?(page.lead_text)

      story_photo?(page.image_url) ? 'scene_or_police_image' : nil
    end

    private

    # Why the image itself can't be a photo of anyone, or nil.
    def image_miss(page, size)
      return 'no_image' unless page.image?
      return 'site_or_stock_image' unless photo_address?(page.image_url)

      'logo_or_banner_shape' if size&.banner?
    end

    def name
      @person.name
    end

    def level_for(page, size)
      return caption_level(page, size) if caption_names?(page)
      return memorial_level(page) if about_person?(page)

      ['medium', 'headline names the person; check the photo is of them']
    end

    # A caption on a protest story or on a story picture can name the person
    # while the photo shows the crowd or the police. A wide news picture
    # with the person named in it is usually the place or the scene.
    def caption_level(page, size)
      if page.title.to_s.match?(CROWD_TITLE) || story_photo?(page.image_url)
        return ['medium', 'caption names the person on a protest or story picture; check the photo']
      end
      return ['medium', WIDE_CAPTION] if size&.wide?

      ['high', 'image caption names the person']
    end

    # A memorial page whose death year doesn't fit the case is likely a
    # namesake's. One whose picture is named like a scene shows the place.
    def memorial_level(page)
      return ['medium', SCENE_MEMORIAL] if story_photo?(page.image_url)

      death = page.title.to_s[LIFE_YEARS, 2]&.to_i
      year = @person.date.to_s[/\A\d{4}/]&.to_i
      if death && year && !(year..(year + 1)).cover?(death)
        return ['medium', "memorial page's years don't match the case; check it is the same person"]
      end

      ['high', 'page is about the person (memorial or obituary)']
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
      [page.image_alt, page.image_url].join(' ').match?(SCENE) ||
        [page.title, page.image_url].join(' ').match?(CAMERA_STILL)
    end
  end
end
