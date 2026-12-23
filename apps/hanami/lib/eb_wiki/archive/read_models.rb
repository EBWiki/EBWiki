# frozen_string_literal: true

require "json"
require_relative "cause_of_death"

module EbWiki
  module Archive
    module Formatting
      def self.date_label(value)
        return if value.nil?

        value.to_date.strftime("%B %-d, %Y")
      end

      def self.when_and_where(date, city, state_label)
        [date_label(date), city, state_label].compact.reject { |part| part.to_s.empty? }.join(" ")
      end

      def self.people(subjects)
        subjects.map { |subject|
          subject.age ? "#{subject.name}, #{subject.age}" : subject.name
        }.join(", ")
      end

      def self.json_for_script(value)
        JSON.generate(value).gsub("<", "\\u003c").gsub(">", "\\u003e").gsub("&", "\\u0026")
      end
    end

    CaseSummary = Data.define(:title, :slug, :city, :date, :state_label, :subject_names) do
      def when_and_where
        Formatting.when_and_where(date, city, state_label)
      end
    end
    SubjectLine = Data.define(:name, :age)
    AgencyLine = Data.define(:name)
    CommentLine = Data.define(:content, :author_name, :created_at)
    CasePage = Data.define(
      :title, :slug, :city, :date, :state_label, :age, :blurb, :overview, :summary,
      :cause_of_death, :subjects, :agencies, :links, :comments
    ) do
      def when_and_where
        Formatting.when_and_where(date, city, state_label)
      end

      def people
        Formatting.people(subjects)
      end

      def cause
        CauseOfDeath.label(cause_of_death)
      end
    end
  end
end
