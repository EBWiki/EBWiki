# frozen_string_literal: true

require 'rails_helper'
require_relative 'people_report_helpers'

RSpec.describe FriendlyPhotos::MatchConfidence do
  include PeopleReportHelpers

  subject(:confidence) { described_class.new(person_for) }

  def bare_hit(**overrides)
    hit(description: '', page_url: nil, image_url: nil, **overrides)
  end

  it 'is high with the name, the incident year and words about the incident' do
    grade = confidence.grade(bare_hit(title: 'Jane Doe 2019', description: 'shot by an officer'))
    expect(grade.level).to eq('high')
    expect(grade.reason).to include('year 2019').and include('incident')
  end

  it 'is high with the name, the city and the incident' do
    expect(confidence.grade(hit).level).to eq('high')
  end

  it 'reads the name from an encoded page address' do
    found = bare_hit(title: '', description: 'Albany police shooting',
                     page_url: 'https://commons.wikimedia.org/wiki/File:Jane_Doe%2C_portrait.jpg')
    expect(confidence.grade(found).level).to eq('high')
  end

  it 'is medium with the name alone' do
    grade = confidence.grade(bare_hit(title: 'Jane Doe', description: 'portrait'))
    expect(grade.level).to eq('medium')
  end

  it 'is medium when date or place agree but nothing mentions the incident' do
    grade = confidence.grade(bare_hit(title: 'Jane Doe in Albany', description: 'at a ball game'))
    expect(grade.level).to eq('medium')
    expect(grade.reason).to include('incident not mentioned')
  end

  it 'uses the page context to confirm date, place and incident' do
    bare = bare_hit(title: 'Jane Doe')
    expect(confidence.grade(bare, context: 'She died in police custody in May 2019.').level).to eq('high')
  end

  it 'is low without the full name' do
    expect(confidence.grade(bare_hit(title: 'Albany City Hall 2019')).level).to eq('low')
  end

  it 'is low when the name is only in the description' do
    found = bare_hit(title: 'Albany parade', description: 'Jane Doe, killed by police in Albany')
    expect(confidence.grade(found).level).to eq('low')
  end

  it 'is low when the first and last name are far apart, as in a list of people' do
    found = bare_hit(title: 'Jane Smith, Mary Brown and Tom Doe in Albany', description: 'police')
    expect(confidence.grade(found).level).to eq('low')
  end

  it 'is low for maps, directories and other documents, whatever they name' do
    map = bare_hit(title: 'Map of Jane Doe County, Albany', description: 'police killed')
    scan = bare_hit(title: 'Jane Doe letter', image_url: 'https://upload.wikimedia.org/x/Jane_Doe.pdf')
    expect([confidence.grade(map), confidence.grade(scan)].map(&:reason))
      .to all(eq(described_class::NOT_A_PORTRAIT))
  end

  it 'does not take part of a word as the place' do
    person = person_for(case_record(city: 'Troy', date: nil))
    grade = described_class.new(person).grade(bare_hit(title: 'Jane Doe at Troyville',
                                                       description: 'police'))
    expect(grade.level).to eq('medium')
  end
end
