# frozen_string_literal: true

# Shared builders for the people image report specs.
module PeopleReportHelpers
  def case_record(**overrides)
    FriendlyPhotos::CaseRecord.new(
      source: 'staging', case_id: 1, slug: 'jane-doe', title: 'Jane Doe', city: 'Albany',
      state_name: 'New York', date: '2019-05-04', subject_names: ['Jane Doe'],
      avatar: nil, default_avatar_url: nil, **overrides
    )
  end

  def person_for(*records, name: 'Jane Doe')
    FriendlyPhotos::Person.new(name: name, cases: records.empty? ? [case_record] : records)
  end

  def hit(**overrides)
    FriendlyPhotos::Hit.new(
      source: 'commons', title: 'File:Jane Doe in Albany 2018.jpg',
      image_url: 'https://upload.wikimedia.org/wikipedia/commons/a/ab/Jane_Doe.jpg',
      page_url: 'https://commons.wikimedia.org/wiki/File:Jane_Doe.jpg',
      license: 'CC BY-SA 4.0', license_url: 'https://creativecommons.org/licenses/by-sa/4.0/',
      author: 'A. Photographer', description: 'Jane Doe, killed by police in 2019', likely_mugshot: false,
      **overrides
    )
  end

  class ReportLogger
    attr_reader :lines

    def initialize
      @lines = []
    end

    def warn(message)
      @lines << message
    end
  end

  class RoutedHttp
    attr_reader :calls

    def initialize(&handler)
      @handler = handler
      @calls = []
    end

    def get_json(url, params)
      @calls << [url, params]
      @handler.call(url, params)
    end
  end
end
