# frozen_string_literal: true

require 'rails_helper'
require_relative 'people_report_helpers'

RSpec.describe FriendlyPhotos::CaseRecord do
  include PeopleReportHelpers

  it 'counts an uploaded photo as a photo' do
    record = case_record(avatar: 'jane.jpg')
    expect(record.photo?).to be(true)
    expect(record.photo_reference).to eq('uploaded:jane.jpg')
  end

  it 'counts a reviewed Wikimedia portrait URL as a photo' do
    url = 'https://upload.wikimedia.org/wikipedia/commons/a/ab/Jane_Doe.jpg'
    expect(case_record(default_avatar_url: url).photo_reference).to eq(url)
  end

  it 'does not count a placeholder or a blank value as a photo' do
    expect(case_record(default_avatar_url: '/assets/default.png').photo?).to be(false)
    expect(case_record(avatar: '  ').photo?).to be(false)
  end

  it 'uses the subjects as the people, else the case title' do
    expect(case_record(subject_names: ['A B', ' ', 'C D']).person_names).to eq(['A B', 'C D'])
    expect(case_record(subject_names: [], title: 'Death of Jane Doe').person_names).to eq(['Death of Jane Doe'])
  end

  it 'keeps each source link once, web addresses only, and round-trips them' do
    record = case_record(source_urls: ['https://a.example/x', ' https://a.example/x ', 'javascript:alert(1)',
                                       'http://b.example/y', ''])
    expect(record.source_urls).to eq(%w[https://a.example/x http://b.example/y])
    expect(described_class.from_h(record.to_h).source_urls).to eq(record.source_urls)
  end

  it 'reads ISO dates and leaves a bad date empty' do
    expect(case_record(date: '2019-05-04').date).to eq(Date.new(2019, 5, 4))
    expect(case_record(date: 'May 2019').date).to be_nil
  end

  it 'round-trips through a hash' do
    record = case_record
    copy = described_class.from_h(JSON.parse(JSON.generate(record.to_h)))
    expect(copy.to_h).to eq(record.to_h)
  end
end
