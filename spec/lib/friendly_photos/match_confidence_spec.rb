# frozen_string_literal: true

require 'rails_helper'
require_relative 'people_report_helpers'

RSpec.describe FriendlyPhotos::MatchConfidence do
  include PeopleReportHelpers

  subject(:confidence) { described_class.new(person_for) }

  it 'is high with the name and the incident year' do
    grade = confidence.grade(hit(title: 'Jane Doe 2019', description: '', page_url: nil, image_url: nil))
    expect(grade.level).to eq('high')
    expect(grade.reason).to include('year 2019')
  end

  it 'is high with the name and the city' do
    expect(confidence.grade(hit).level).to eq('high')
  end

  it 'reads the name from an encoded page address' do
    found = hit(title: '', description: 'Albany', image_url: nil,
                page_url: 'https://commons.wikimedia.org/wiki/File:Jane_Doe%2C_portrait.jpg')
    expect(confidence.grade(found).level).to eq('high')
  end

  it 'is medium with the name alone' do
    grade = confidence.grade(hit(title: 'Jane Doe', description: 'portrait', page_url: nil, image_url: nil))
    expect(grade.level).to eq('medium')
  end

  it 'uses the page context to confirm date or place' do
    bare = hit(title: 'Jane Doe', description: '', page_url: nil, image_url: nil)
    expect(confidence.grade(bare, context: 'She died in May 2019.').level).to eq('high')
  end

  it 'is low without the full name' do
    expect(confidence.grade(hit(title: 'Albany City Hall 2019', description: '', page_url: nil,
                                image_url: nil)).level).to eq('low')
  end

  it 'does not take part of a word as the place' do
    person = person_for(case_record(city: 'Troy', date: nil))
    grade = described_class.new(person).grade(hit(title: 'Jane Doe at Troyville', description: '',
                                                  page_url: nil, image_url: nil))
    expect(grade.level).to eq('medium')
  end
end
