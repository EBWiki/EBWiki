# frozen_string_literal: true

require 'date'
require_relative 'source_policy'

module FriendlyPhotos
  # One case as exported from one EBWiki database: who it is about, where and
  # when it happened, and which photo the case page shows today. Plain values
  # only, so the same record works for a Rails export, a JSON file or a test.
  class CaseRecord
    FIELDS = %i[source case_id slug title city state_name date subject_names avatar
                default_avatar_url source_urls].freeze
    WEB_ADDRESS = %r{\Ahttps?://[^\s/]+}i

    attr_reader(*FIELDS)

    def self.from_h(hash, source: nil)
      values = hash.transform_keys(&:to_sym)
      new(**FIELDS.to_h { |field| [field, values[field]] }, source: source || values[:source])
    end

    # rubocop:disable-next Metrics/ParameterLists, Metrics/MethodLength, Metrics/AbcSize
    def initialize(source:, case_id:, title:, slug: nil, city: nil, state_name: nil, date: nil,
                   subject_names: [], avatar: nil, default_avatar_url: nil, source_urls: [])
      @source = text(source)
      @case_id = case_id
      @slug = text(slug)
      @title = text(title)
      @city = text(city)
      @state_name = text(state_name)
      @date = parse_date(date)
      @subject_names = Array(subject_names).map { |name| text(name) }.reject(&:empty?)
      @avatar = text(avatar)
      @default_avatar_url = text(default_avatar_url)
      @source_urls = web_addresses(source_urls)
    end

    # The case page's rule: an uploaded photo, else a reviewed portrait URL.
    # A leftover placeholder in default_avatar_url doesn't count.
    def photo?
      !photo_reference.nil?
    end

    def photo_reference
      return "uploaded:#{avatar}" unless avatar.empty?

      SourcePolicy.reviewed_portrait_url(default_avatar_url)
    end

    # The people a case is about: its subjects, else the case title.
    def person_names
      subject_names.empty? ? [title] : subject_names
    end

    def to_h
      FIELDS.to_h { |field| [field, public_send(field)] }.merge(date: date&.iso8601)
    end

    private

    def text(value)
      value.to_s.strip
    end

    # The case's source links (news stories and the like): web addresses
    # only, each once, in the order given.
    def web_addresses(values)
      Array(values).map { |value| text(value) }.grep(WEB_ADDRESS).uniq
    end

    def parse_date(value)
      return value if value.is_a?(Date)
      return if value.to_s.strip.empty?

      Date.iso8601(value.to_s.strip)
    rescue Date::Error
      nil
    end
  end
end
