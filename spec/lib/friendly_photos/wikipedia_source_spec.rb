# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FriendlyPhotos::WikipediaSource do
  let(:calls) { [] }
  let(:events) { [] }

  def fixture(name)
    JSON.parse(Rails.root.join('spec/fixtures/friendly_photos', name).read)
  end

  def fake_http(rights_body)
    recorded = calls
    wikipedia = fixture('wikipedia_two_portraits.json')
    wikipedia_api = described_class::API
    Object.new.tap do |http|
      http.define_singleton_method(:get_json) do |url, params|
        recorded << { url: url, params: params }
        next wikipedia if url == wikipedia_api
        raise rights_body if rights_body.is_a?(Exception)

        rights_body
      end
    end
  end

  def fake_reporter
    recorded = events
    Object.new.tap do |reporter|
      reporter.define_singleton_method(:report) { |**fields| recorded << fields }
    end
  end

  def search(rights_body)
    http = fake_http(rights_body)
    reporter = fake_reporter
    rights = FriendlyPhotos::CommonsRights.new(http: http, reporter: reporter)
    described_class.new(http: http, rights: rights, reporter: reporter).call(query: 'Jane Doe')
  end

  def rights_calls
    calls.select { |call| call[:params][:titles] }
  end

  it 'asks Commons for the rights of every result in one request' do
    search(fixture('commons_rights_two_files.json'))

    expect(rights_calls.size).to eq(1)
    expect(rights_calls.first[:params][:titles])
      .to eq('File:Jane_Doe_portrait.jpg|File:Jane_Doe_1999.jpg')
  end

  it 'gives each result its own rights, matching titles Commons returns with spaces' do
    hits = search(fixture('commons_rights_two_files.json')).index_by(&:title)

    expect(hits['Jane Doe'].license).to eq('CC BY 4.0')
    expect(hits['Jane Doe (activist)'].license).to eq('CC BY-SA 4.0')
    expect(hits['Jane Doe (activist)'].license_url)
      .to eq('https://creativecommons.org/licenses/by-sa/4.0/')
  end

  it 'still lists every result once, without rights, when the batch request fails' do
    hits = search(FriendlyPhotos::RequestError.new('http_504'))

    expect(hits.map(&:title)).to contain_exactly('Jane Doe', 'Jane Doe (activist)')
    expect(hits.map(&:license_url)).to all(be_nil)
    expect(rights_calls.size).to eq(1)
    expect(events.map { |event| event[:event] }).to eq(['commons_rights_lookup_failed'])
  end
end

RSpec.describe FriendlyPhotos::CommonsRights do
  it 'matches a file name with underscores to the title Commons returns' do
    expect(described_class.key('Jane_Doe_portrait.jpg'))
      .to eq(described_class.key('File:Jane Doe portrait.jpg'))
  end

  it 'treats a lower-case first letter as the same file, as MediaWiki does' do
    expect(described_class.key('jane_doe.jpg')).to eq('Jane doe.jpg')
  end
end
