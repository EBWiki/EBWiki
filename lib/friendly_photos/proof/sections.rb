# frozen_string_literal: true

require 'csv'
require_relative 'entry'

module FriendlyPhotos
  module Proof
    # Turns the two report CSVs into the contact sheet's sections: sure news
    # and memorial photos, news photos to check, free-license photos to
    # check, and photos listed for review only (named, never drawn).
    class Sections
      Section = Struct.new(:key, :title, :people, keyword_init: true)

      SHORT_REASONS = {
        'image caption names the person' => 'caption names them',
        'page is about the person (memorial or obituary)' => 'memorial or obituary page',
        'headline names the person; check the photo is of them' => 'headline names them'
      }.freeze
      REASON_LIMIT = 60

      def initialize(news_rows:, image_rows:)
        @news_rows = news_rows
        @image_rows = image_rows
      end

      def self.from_files(news_path:, image_path:)
        read = ->(path) { CSV.read(path, headers: true, encoding: 'UTF-8').map(&:to_h) }
        new(news_rows: read.call(news_path), image_rows: read.call(image_path))
      end

      def to_a
        [
          Section.new(key: 'news_sure', title: 'News and memorial photos: sure match',
                      people: news('found')),
          Section.new(key: 'news_check', title: 'News and memorial photos: to check',
                      people: news('unsure')),
          Section.new(key: 'free_check', title: 'Free-license photos: to check', people: free),
          Section.new(key: 'review_only', title: 'Listed for review only (photo not shown)',
                      people: news('flagged_only', show: false))
        ]
      end

      private

      def news(status, show: true)
        pick(@news_rows, status).map do |row|
          entry(row, source: row['owner'], show: show, note: hidden_note(row, show))
        end
      end

      def free
        pick(@image_rows, 'unsure').map do |row|
          source = [row['candidate_source'], row['license']].reject { |part| part.to_s.empty? }
          entry(row, source: source.join(' · '), show: true)
        end
      end

      def pick(rows, status)
        rows.select { |row| row['status'] == status }.sort_by { |row| row['person_name'].to_s }
      end

      def entry(row, source:, show:, note: nil)
        Entry.new(person: row['person_name'], case_slug: first_slug(row['case_slugs']),
                  place: place(row), image_url: row['image_url'], source: source,
                  reason: short_reason(row['match_reason']), show_image: show, note: note)
      end

      def hidden_note(row, show)
        return nil if show
        return 'booking photo' if row['flagged_booking_photo'] == 'yes'

        'scene or police camera still'
      end

      def first_slug(slugs)
        slugs.to_s.split(';').first.to_s.split(':', 2).last.to_s.strip
      end

      def place(row)
        [[row['city'], row['state']].reject { |part| part.to_s.empty? }.join(', '),
         row['incident_date']].reject { |part| part.to_s.empty? }.join(' · ')
      end

      def short_reason(reason)
        SHORT_REASONS.fetch(reason.to_s) { reason.to_s[0, REASON_LIMIT] }
      end
    end
  end
end
