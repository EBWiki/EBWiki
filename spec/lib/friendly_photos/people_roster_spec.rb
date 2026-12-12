# frozen_string_literal: true

require 'rails_helper'
require_relative 'people_report_helpers'

RSpec.describe FriendlyPhotos::PeopleRoster do
  include PeopleReportHelpers

  it 'merges the same person from two databases by name and incident date' do
    staging = case_record(source: 'staging', case_id: 1)
    production = case_record(source: 'production', case_id: 9, subject_names: ['JANE DOE'])
    people = described_class.new([staging, production]).to_a
    expect(people.size).to eq(1)
    expect(people.first.sources).to eq(%w[staging production])
  end

  it 'keeps two people with the same name and different dates apart' do
    other = case_record(case_id: 2, date: '2001-01-01')
    expect(described_class.new([case_record, other]).size).to eq(2)
  end

  it 'falls back to name and state when the date is missing' do
    a = case_record(case_id: 1, date: nil)
    b = case_record(source: 'production', case_id: 2, date: nil)
    c = case_record(case_id: 3, date: nil, state_name: 'Ohio')
    expect(described_class.new([a, b, c]).size).to eq(2)
  end

  it 'lists one person per subject and skips empty names' do
    record = case_record(subject_names: ['Jane Doe', 'John Roe', '!!'])
    expect(described_class.new([record]).map { |person| person.name.display }).to eq(['Jane Doe', 'John Roe'])
  end

  it 'reports a photo when any of the merged cases has one' do
    with_photo = case_record(source: 'production', case_id: 3, avatar: 'jane.jpg')
    expect(described_class.new([case_record, with_photo]).first.photo?).to be(true)
  end
end
