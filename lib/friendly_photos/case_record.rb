# frozen_string_literal: true

require 'date'
require_relative 'source_policy'

module FriendlyPhotos
  # One case as exported from one EBWiki database: who it is about, where and
  # when it happened, and which photo the case page shows today. Plain values
  # only, so the same record works for a Rails export, a JSON file or a test.
  class CaseRecord
    FIELDS = %i[source case_id slug title city state_name date subject_names avatar default_avatar_url].freeze

    attr_reader(*FIELDS)

    def self.from_h(hash, source: nil)
      values = hash.transform_keys(&:to_sym)
      new(
        source: source || values[:source],
        case_id: values[:case_id],
        slug: values[:slug],
        title: values[:title],
        city: values[:city],
        state_name: values[:state_name],
        date: values[:date],
        subject_names: values[:subject_names],
        avatar: values[:avatar],
        default_avatar_url: values[:default_avatar_url]
      )
    end

    # rubocop:disable Metrics/ParameterLists
    def initialize(source:, case_id:, title:, slug: nil, city: nil, state_name: nil, date: nil,
                   subject_names: [], avatar: nil, default_avatar_url: nil)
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
    end
    # rubocop:enable Metrics/ParameterLists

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

    def parse_date(value)
      return value if value.is_a?(Date)
      return if value.to_s.strip.empty?

      Date.iso8601(value.to_s.strip)
    rescue Date::Error
      nil
    end
  end
end
