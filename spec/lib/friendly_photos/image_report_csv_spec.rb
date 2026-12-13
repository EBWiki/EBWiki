# frozen_string_literal: true

require 'rails_helper'
require 'csv'
require_relative 'people_report_helpers'

RSpec.describe FriendlyPhotos::ImageReportCsv do
  include PeopleReportHelpers

  def rows_for(*rows)
    CSV.parse(described_class.new(base_urls: { 'staging' => 'https://staging.ebwiki.org/' }).generate(rows),
              headers: true)
  end

  it 'writes the photo, its source, rights and the case links' do
    row = FriendlyPhotos::ImageReport.new(search: ->(_p) { [[hit], 0, 3] }).call([person_for]).first
    line = rows_for(row).first
    expect(line['person_name']).to eq('Jane Doe')
    expect(line['status']).to eq('found_free')
    expect(line['case_urls']).to eq('https://staging.ebwiki.org/cases/jane-doe')
    expect(line['image_url']).to eq(hit.image_url)
    expect(line['source_page_url']).to eq(hit.page_url)
    expect(line['license']).to eq('CC BY-SA 4.0')
    expect(line['author']).to eq('A. Photographer')
    expect(line['flagged_booking_photo']).to eq('no')
    expect(line['use_conditions']).to eq('share changes under the same license')
  end

  it 'leaves the photo columns empty for a person not found' do
    row = FriendlyPhotos::ImageReport::Row.new(person: person_for, status: 'not_found', alternates: [], failures: 0)
    line = rows_for(row).first
    expect(line['image_url']).to be_nil.or eq('')
    expect(line.headers).to eq(described_class::HEADERS)
  end

  it 'keeps a cell from being read as a formula' do
    person = person_for(case_record(subject_names: ['=HYPERLINK("x")']), name: '=HYPERLINK("x")')
    row = FriendlyPhotos::ImageReport::Row.new(person: person, status: 'not_found', alternates: [], failures: 0)
    expect(rows_for(row).first['person_name']).to start_with("'=")
  end
end
