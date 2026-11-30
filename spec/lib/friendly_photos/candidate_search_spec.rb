# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FriendlyPhotos::CandidateSearch do
  let(:logger) { MemoryLogger.new }
  let(:reporter) { FriendlyPhotos::ErrorReporter.new(logger: logger) }

  def fixture(name)
    JSON.parse(Rails.root.join('spec/fixtures/friendly_photos', name).read)
  end

  def search(responses)
    described_class.new(
      name: 'Jane Doe',
      city: 'Albany',
      http: FakeHttp.new { |url, params| body_for(responses, url, params) },
      reporter: reporter
    ).call
  end

  def body_for(responses, url, params)
    result = responses.fetch(route(url, params))
    raise result if result.is_a?(Exception)

    result
  end

  def route(url, params)
    return :wikipedia if host_name(url) == 'en.wikipedia.org'
    return :rights if params[:titles]
    return :commons if params.key?(:generator)

    :openverse
  end

  def host_name(url)
    URI.parse(url.to_s).host
  rescue URI::InvalidURIError
    nil
  end

  def base_responses
    {
      wikipedia: fixture('wikipedia_pageimages.json'),
      rights: fixture('commons_rights_success.json'),
      commons: { 'query' => { 'pages' => {} } },
      openverse: fixture('openverse_empty.json')
    }
  end

  it 'asks Wikipedia for the file name and keeps the Commons rights link' do
    http = FakeHttp.new { |url, params| body_for(base_responses, url, params) }
    hits = described_class.new(
      name: 'Jane Doe', city: 'Albany', http: http, reporter: reporter
    ).call
    wikipedia_hit = hits.find { |hit| hit.source == 'wikipedia' }

    expect(wikipedia_hit.license).to eq('CC BY 4.0')
    expect(wikipedia_hit.license_url).to eq('https://creativecommons.org/licenses/by/4.0/')
    wikipedia_call = http.calls.find { |call| host_name(call[:url]) == 'en.wikipedia.org' }
    rights_call = http.calls.find { |call| call[:params][:titles] }
    expect(wikipedia_call[:params][:piprop]).to eq('original|name')
    expect(rights_call[:params][:titles]).to eq('File:Jane_Doe_portrait.jpg')
    expect(logger.lines.join).not_to include('Jane')
  end

  it 'keeps the Wikipedia portrait when Commons rights metadata is missing' do
    hits = search(base_responses.merge(rights: fixture('commons_rights_empty.json')))
    wikipedia_hit = hits.find { |hit| hit.source == 'wikipedia' }

    expect(wikipedia_hit.license).to eq('Wikipedia page image')
    expect(wikipedia_hit.license_url).to be_nil
    expect(events).to include(hash_including('event' => 'commons_rights_empty_response'))
    expect(logger.lines.join).not_to include('Jane')
  end

  it 'keeps the Wikipedia portrait when the Commons rights payload is malformed' do
    hits = search(base_responses.merge(rights: fixture('commons_rights_malformed.json')))
    wikipedia_hit = hits.find { |hit| hit.source == 'wikipedia' }

    expect(wikipedia_hit.license).to eq('Wikipedia page image')
    expect(events).to include(hash_including('event' => 'commons_rights_unexpected_page'))
  end

  it 'keeps the Wikipedia portrait when the Commons rights request fails' do
    hits = search(base_responses.merge(rights: FriendlyPhotos::RequestError.new('http_500')))
    wikipedia_hit = hits.find { |hit| hit.source == 'wikipedia' }

    expect(wikipedia_hit.license).to eq('Wikipedia page image')
    expect(events).to include(
      hash_including(
        'event' => 'commons_rights_lookup_failed',
        'error_class' => 'FriendlyPhotos::RequestError',
        'error_message' => 'http_500'
      )
    )
    expect(logger.lines.join).not_to include('Jane')
  end

  it 'keeps other portraits when Wikipedia itself fails' do
    hits = search(
      base_responses.merge(
        wikipedia: FriendlyPhotos::RequestError.new('network_error'),
        commons: fixture('commons_search_public_domain.json')
      )
    )

    expect(hits.map(&:title)).to include('File:County_archive.jpg')
    expect(events).to include(
      hash_including(
        'event' => 'friendly_photos_source_search_failed',
        'provider' => 'wikipedia'
      )
    )
    expect(logger.lines.join).not_to include('Jane')
  end

  it 'flags a booking photo and still returns it for review' do
    commons = fixture('commons_search_public_domain.json')
    commons['query']['pages']['200']['imageinfo'][0]['extmetadata']['ImageDescription'] = {
      'value' => 'County jail booking photo'
    }
    hits = search(base_responses.merge(wikipedia: { 'query' => { 'pages' => {} } }, commons: commons))
    booking = hits.find { |hit| hit.title == 'File:County_archive.jpg' }

    expect(booking.likely_mugshot).to be(true)
  end

  def events
    logger.lines.map { |line| JSON.parse(line) }
  end
end

class FakeHttp
  attr_reader :calls

  def initialize(&handler)
    @handler = handler
    @calls = []
  end

  def get_json(url, params)
    @calls << { url: url, params: params }
    @handler.call(url, params)
  end
end

class MemoryLogger
  attr_reader :lines

  def initialize
    @lines = []
  end

  def warn(message)
    @lines << message
  end
end
