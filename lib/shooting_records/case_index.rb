# frozen_string_literal: true

module ShootingRecords
  # Normalized names of every in-window (2020-01-01+) case's subjects and title,
  # built once per run so each record is compared without reloading every case.
  # It plucks only the columns it needs rather than `cases.*`, so it doesn't
  # depend on columns such as the search vector.
  class CaseIndex
    CaseEntry = Struct.new(:id, :date, :state_id, :city, :title_name, :subject_names)

    def self.build
      rows = Case.where(date: EARLIEST_DATE..).order(:id)
                 .pluck(:id, :date, :state_id, :city, :title)
      names = subject_names_by_case(rows.map(&:first))
      entries = rows.map do |id, date, state, city, title|
        CaseEntry.new(id, date, state, city.to_s.downcase, Name.normalize(title),
                      names.fetch(id, []))
      end
      new(entries)
    end

    def self.subject_names_by_case(case_ids)
      return {} if case_ids.empty?

      rows = Subject.where(case_id: case_ids).pluck(:case_id, :name)
      rows.each_with_object({}) { |(id, name), by| (by[id] ||= []) << Name.normalize(name) }
    end

    def initialize(entries)
      @entries = entries
    end

    # Cases with a subject of this name first, then cases whose title holds the name.
    # A title match on a case whose subjects name someone else is kept, and the
    # matcher reports it as ambiguous rather than as a match.
    def named(normalized_name)
      return [] if normalized_name.blank?

      by_subject = @entries.select { |entry| entry.subject_names.include?(normalized_name) }
      by_title = (@entries - by_subject).select do |entry|
        " #{entry.title_name} ".include?(" #{normalized_name} ")
      end
      by_subject + by_title
    end

    def same_day_and_place(date, state_id, city)
      @entries.select do |entry|
        entry.date == date && entry.state_id == state_id && entry.city == city.downcase
      end
    end
  end
end
