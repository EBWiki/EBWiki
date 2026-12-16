# frozen_string_literal: true

module ShootingRecords
  # Builds a new case, its subject and its source link from one valid record.
  class CaseBuilder
    def initialize(record, summary: Importer::EDIT_SUMMARY)
      @record = record
      @summary = summary
    end

    def create!
      kase = Case.new(case_attributes)
      kase.subjects.build(name: @record.name, age: @record.age.presence&.to_i)
      kase.links.build(url: @record.source_url, title: @record.source_title.presence)
      kase.save!
      kase
    end

    private

    def case_attributes
      { title: @record.name, date: @record.date, city: @record.city, state: @record.state,
        cause_of_death: 'shooting', overview: "#{sentence} Source: #{@record.source_url}",
        blurb: sentence.truncate(Case::MAX_BLURB_CHARACTERS), summary: @summary }
    end

    def sentence
      who = @record.age.present? ? "#{@record.name}, #{@record.age}," : @record.name
      "#{who} was shot by police in #{@record.city}, #{@record.state_code} " \
        "on #{@record.date.strftime('%B %-d, %Y')}."
    end
  end
end
