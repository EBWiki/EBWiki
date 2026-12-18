# frozen_string_literal: true

require 'rails_helper'
require_relative 'people_report_helpers'

RSpec.describe FriendlyPhotos::ImageReport do
  include PeopleReportHelpers

  def report_for(person, hits, failures: 0, context: ->(_url) {})
    described_class.new(search: ->(_person) { [hits, failures, 3] }, context: context).call([person]).first
  end

  it 'marks a person who already has a photo without searching' do
    search = ->(_person) { raise 'should not search' }
    person = person_for(case_record(avatar: 'jane.jpg'))
    row = described_class.new(search: search).call([person]).first
    expect(row.status).to eq('has_image')
  end

  it 'finds a freely licensed photo with a confident match' do
    row = report_for(person_for, [hit])
    expect(row.status).to eq('found_free')
    expect(row.grade.level).to eq('high')
    expect(row.rights).to eq('free')
  end

  it 'marks a confident match without a free license as not free' do
    expect(report_for(person_for, [hit(license: 'Non-free, fair use')]).status).to eq('found_not_free')
    expect(report_for(person_for, [hit(license: '', license_url: nil)]).status).to eq('found_not_free')
  end

  it 'counts a non-commercial license as free only when the site is non-commercial' do
    photo = hit(license: 'CC BY-NC 2.0', license_url: nil)
    expect(report_for(person_for, [photo]).status).to eq('found_not_free')
    row = described_class.new(search: ->(_person) { [[photo], 0, 3] }, non_commercial_ok: true)
                         .call([person_for]).first
    expect(row.status).to eq('found_free')
  end

  it 'marks a name-only match as unsure' do
    row = report_for(person_for, [hit(title: 'Jane Doe', description: '', page_url: nil)])
    expect(row.status).to eq('unsure')
  end

  it 'checks the page text before calling a name-only match unsure' do
    page = 'https://en.wikipedia.org/wiki/Killing_of_Jane_Doe'
    found = hit(source: 'wikipedia', title: 'Killing of Jane Doe', description: '', page_url: page)
    row = report_for(person_for, [found], context: ->(url) { url == page ? 'killed in Albany' : nil })
    expect(row.status).to eq('found_free')
  end

  it 'lists a booking photo only when nothing else matches' do
    flagged = hit(likely_mugshot: true)
    expect(report_for(person_for, [flagged]).status).to eq('flagged_only')
    row = report_for(person_for, [flagged, hit(image_url: 'https://upload.wikimedia.org/x.jpg')])
    expect(row.status).to eq('found_free')
    expect(row.alternates).to be_empty
  end

  it 'prefers a confident match, then a free license' do
    unsure = hit(title: 'Jane Doe', description: '', page_url: nil, image_url: 'https://upload.wikimedia.org/1.jpg')
    unknown = hit(license: '', license_url: nil, image_url: 'https://upload.wikimedia.org/2.jpg')
    free = hit(image_url: 'https://upload.wikimedia.org/3.jpg')
    row = report_for(person_for, [unsure, unknown, free])
    expect(row.hit).to eq(free)
    expect(row.alternates).to eq([unknown, unsure])
  end

  it 'ignores hits that do not name the person' do
    expect(report_for(person_for, [hit(title: 'Albany', description: '', page_url: nil, image_url: nil)]).status)
      .to eq('not_found')
  end

  it 'tells a failed search from an empty one' do
    expect(report_for(person_for, [], failures: 3).status).to eq('search_error')
    expect(report_for(person_for, [], failures: 1).status).to eq('not_found')
  end

  it 'keeps rows in input order with several workers and counts them' do
    people = Array.new(6) { |index| person_for(case_record(case_id: index), name: "Jane Doe#{index}") }
    rows = described_class.new(search: ->(_person) { [[], 0, 3] }, workers: 3).call(people)
    expect(rows.map(&:person)).to eq(people)
    expect(described_class.counts(rows)).to include('not_found' => 6, 'people' => 6, 'found_free' => 0)
  end
end
