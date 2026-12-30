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
  let(:events) { [] }

  def rights_with(body)
    reply = body
    http = Object.new.tap { |fake| fake.define_singleton_method(:get_json) { |_url, _params| reply } }
    recorded = events
    reporter = Object.new.tap do |fake|
      fake.define_singleton_method(:report) { |**fields| recorded << fields }
    end
    described_class.new(http: http, reporter: reporter)
  end

  def page(title, license: nil, license_url: nil, meta: nil)
    meta ||= {
      'LicenseShortName' => { 'value' => license },
      'LicenseUrl' => { 'value' => license_url }
    }
    { 'title' => title, 'imageinfo' => [{ 'extmetadata' => meta }] }
  end

  def reply(pages, normalized: [])
    { 'query' => { 'normalized' => normalized, 'pages' => pages.each_with_index.to_h { |p, i| [i.to_s, p] } } }
  end

  it 'matches each requested name to its page through the normalized list' do
    rights = rights_with(reply(
                           [page('File:Jane Doe portrait.jpg', license: 'CC BY 4.0')],
                           normalized: [{ 'from' => 'File:Jane_Doe_portrait.jpg',
                                          'to' => 'File:Jane Doe portrait.jpg' }]
                         ))

    expect(rights.call_many(['Jane_Doe_portrait.jpg']))
      .to eq('Jane_Doe_portrait.jpg' => { license: 'CC BY 4.0', license_url: '' })
  end

  it 'keeps two files apart when only a local case rule would join them' do
    rights = rights_with(reply([
                                 page('File:ßportrait.jpg', license: 'CC BY 4.0'),
                                 page('File:SSportrait.jpg', license: 'All rights reserved')
                               ]))

    found = rights.call_many(["ßportrait.jpg", 'SSportrait.jpg'])

    expect(found["ßportrait.jpg"][:license]).to eq('CC BY 4.0')
    expect(found['SSportrait.jpg'][:license]).to eq('All rights reserved')
  end

  it 'keeps valid rights when another record in the batch is malformed' do
    rights = rights_with(reply([
                                 page('File:Good.jpg', license: 'CC BY-SA 4.0',
                                                       license_url: 'https://creativecommons.org/licenses/by-sa/4.0/'),
                                 page('File:Odd.jpg', meta: { 'LicenseUrl' => 'not an object',
                                                              'LicenseShortName' => ['x'] }),
                                 'not a page'
                               ]))

    found = rights.call_many(['Good.jpg', 'Odd.jpg'])

    expect(found['Good.jpg']).to eq(license: 'CC BY-SA 4.0',
                                    license_url: 'https://creativecommons.org/licenses/by-sa/4.0/')
    expect(found).not_to have_key('Odd.jpg')
    expect(events.map { |event| event[:event] }).to eq(['commons_rights_unexpected_page'])
  end

  it 'never joins a missing normalization target to a record with no title' do
    rights = rights_with(reply([page('File:Good.jpg', license: 'CC BY 4.0'), page(nil, license: 'CC0')],
                               normalized: [{ 'from' => 'File:Broken.jpg' }]))

    expect(rights.call_many(['Good.jpg', 'Broken.jpg']).keys).to eq(['Good.jpg'])
    expect(events.map { |event| event[:event] }).to eq(['commons_rights_unexpected_page'])
  end

  it 'never joins a blank normalization target to a record with a blank title' do
    rights = rights_with(reply([page('File:Good.jpg', license: 'CC BY 4.0'), page('   ', license: 'CC0')],
                               normalized: [{ 'from' => 'File:Broken.jpg', 'to' => '   ' }]))

    expect(rights.call_many(['Good.jpg', 'Broken.jpg']).keys).to eq(['Good.jpg'])
    expect(events.map { |event| event[:event] }).to eq(['commons_rights_unexpected_page'])
  end

  it 'drops only the unreadable record when one license string fails to parse' do
    rights = rights_with(reply([
                                 page('File:Good.jpg', license: 'CC BY 4.0'),
                                 page('File:Bad.jpg', license: '&#55296;')
                               ]))

    found = rights.call_many(['Good.jpg', 'Bad.jpg'])

    expect(found).to eq('Good.jpg' => { license: 'CC BY 4.0', license_url: '' })
    expect(events.map { |event| event[:event] }).to eq(['commons_rights_unexpected_page'])
  end

  it 'treats a license value that is not text as missing, so the file gets no rights' do
    rights = rights_with(reply([
                                 page('File:Good.jpg', license: 'CC BY 4.0'),
                                 page('File:Object.jpg', meta: { 'LicenseShortName' => { 'value' => {} },
                                                                 'LicenseUrl' => { 'value' => [] } }),
                                 page('File:Number.jpg', meta: { 'LicenseShortName' => { 'value' => 4 } })
                               ]))

    found = rights.call_many(['Good.jpg', 'Object.jpg', 'Number.jpg'])

    expect(found.keys).to eq(['Good.jpg'])
    expect(found['Good.jpg'][:license]).to eq('CC BY 4.0')
  end
end
