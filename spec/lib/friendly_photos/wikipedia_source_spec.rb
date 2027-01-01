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
    about = method(:reply_about)
    Object.new.tap do |http|
      http.define_singleton_method(:get_json) do |url, params|
        recorded << { url: url, params: params }
        next wikipedia if url == wikipedia_api
        raise rights_body if rights_body.is_a?(Exception)

        about.call(rights_body, params[:titles])
      end
    end
  end

  # Cuts the two-file fixture down to what Commons sends for one title.
  def reply_about(body, title)
    mapping = body.dig('query', 'normalized').find { |entry| entry['from'] == title }
    page = body.dig('query', 'pages').values.find { |entry| entry['title'] == mapping['to'] }
    { 'query' => { 'normalized' => [mapping], 'pages' => { page['pageid'].to_s => page } } }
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

  it 'asks Commons for the rights of one file per request' do
    search(fixture('commons_rights_two_files.json'))

    expect(rights_calls.map { |call| call[:params][:titles] })
      .to eq(['File:Jane_Doe_portrait.jpg', 'File:Jane_Doe_1999.jpg'])
  end

  it 'gives each result its own rights, matching titles Commons returns with spaces' do
    hits = search(fixture('commons_rights_two_files.json')).index_by(&:title)

    expect(hits['Jane Doe'].license).to eq('CC BY 4.0')
    expect(hits['Jane Doe (activist)'].license).to eq('CC BY-SA 4.0')
    expect(hits['Jane Doe (activist)'].license_url)
      .to eq('https://creativecommons.org/licenses/by-sa/4.0/')
  end

  it 'still lists every result once, without rights, when the rights requests fail' do
    hits = search(FriendlyPhotos::RequestError.new('http_504'))

    expect(hits.map(&:title)).to contain_exactly('Jane Doe', 'Jane Doe (activist)')
    expect(hits.map(&:license_url)).to all(be_nil)
    expect(rights_calls.size).to eq(2)
    expect(events.map { |event| event[:event] }).to eq(['commons_rights_lookup_failed'] * 2)
  end
end

RSpec.describe FriendlyPhotos::CommonsRights do
  let(:events) { [] }
  let(:asked) { [] }

  # Answers each request with the block's reply for the title asked for.
  def rights_answering(&answer)
    seen = asked
    http = Object.new.tap do |fake|
      fake.define_singleton_method(:get_json) do |_url, params|
        seen << params[:titles]
        answer.call(params[:titles])
      end
    end
    recorded = events
    reporter = Object.new.tap do |fake|
      fake.define_singleton_method(:report) { |**fields| recorded << fields }
    end
    described_class.new(http: http, reporter: reporter)
  end

  # The same reply whatever was asked, for replies that are about something else.
  def rights_with(body)
    rights_answering { body }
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

  def mapping(from, to)
    { 'from' => from, 'to' => to }
  end

  def event_names
    events.map { |event| event[:event] }
  end

  it 'matches the requested name to its page through the name mapping' do
    rights = rights_with(reply([page('File:Jane Doe portrait.jpg', license: 'CC BY 4.0')],
                               normalized: [mapping('File:Jane_Doe_portrait.jpg', 'File:Jane Doe portrait.jpg')]))

    expect(rights.call_many(['Jane_Doe_portrait.jpg']))
      .to eq('Jane_Doe_portrait.jpg' => { license: 'CC BY 4.0', license_url: '' })
    expect(events).to be_empty
  end

  it 'keeps two files apart when only a local case rule would join them' do
    rights = rights_answering do |title|
      license = title == 'File:ßportrait.jpg' ? 'CC BY 4.0' : 'All rights reserved'
      reply([page(title, license: license)])
    end

    found = rights.call_many(['ßportrait.jpg', 'SSportrait.jpg'])

    expect(found['ßportrait.jpg'][:license]).to eq('CC BY 4.0')
    expect(found['SSportrait.jpg'][:license]).to eq('All rights reserved')
  end

  it 'never follows a second name mapping entry that points one file at another' do
    rights = rights_with(reply([page('File:B portrait.jpg', license: 'CC BY-SA 4.0')],
                               normalized: [mapping('File:A.jpg', 'File:A portrait.jpg'),
                                            mapping('File:A.jpg', 'File:B portrait.jpg')]))

    expect(rights.call_many(['A.jpg'])).to eq({})
    expect(event_names).to eq(['commons_rights_unexpected_page'])
  end

  it 'leaves the license unresolved when the reply holds more than one page' do
    rights = rights_with(reply([page('File:Good.jpg', license: 'CC BY 4.0'),
                                page('File:Other.jpg', license: 'CC0')]))

    expect(rights.call_many(['Good.jpg'])).to eq({})
    expect(event_names).to eq(['commons_rights_unexpected_page'])
  end

  it 'leaves the license unresolved when the page is a different file' do
    rights = rights_with(reply([page('File:Other.jpg', license: 'CC0')]))

    expect(rights.call_many(['Good.jpg'])).to eq({})
    expect(event_names).to eq(['commons_rights_unexpected_page'])
  end

  it 'leaves the license unresolved when the name mapping starts from a different file' do
    rights = rights_with(reply([page('File:Other file.jpg', license: 'CC0')],
                               normalized: [mapping('File:Other_file.jpg', 'File:Other file.jpg')]))

    expect(rights.call_many(['Good.jpg'])).to eq({})
    expect(event_names).to eq(['commons_rights_unexpected_page'])
  end

  ['   ', "\u00A0", "\u3000", "File:\u00A0", "File:\u3000\u2003", "File:\u200B"].each do |blank|
    it "never matches the blank name #{blank.dump} to a page" do
      rights = rights_with(reply([page(blank, license: 'CC0')],
                                 normalized: [mapping('File:Broken.jpg', blank)]))

      expect(rights.call_many(['Broken.jpg'])).to eq({})
      expect(event_names).to eq(['commons_rights_unexpected_page'])
    end
  end

  it 'asks nothing for a file name made only of Unicode spaces' do
    rights = rights_with(reply([page("File:\u00A0", license: 'CC0')]))

    expect(rights.call_many(['', '  ', "\u00A0\u3000"])).to eq({})
    expect(asked).to be_empty
  end

  it 'drops only the malformed record, and keeps the rights of the other files' do
    rights = rights_answering do |title|
      case title
      when 'File:Good.jpg' then reply([page(title, license: 'CC BY-SA 4.0')])
      when 'File:Odd.jpg'
        reply([page(title, meta: { 'LicenseUrl' => 'not an object', 'LicenseShortName' => ['x'] })])
      else reply(['not a page'])
      end
    end

    found = rights.call_many(['Odd.jpg', 'Broken.jpg', 'Good.jpg'])

    expect(found).to eq('Good.jpg' => { license: 'CC BY-SA 4.0', license_url: '' })
    expect(event_names).to eq(['commons_rights_unexpected_page'])
  end

  it 'drops only the unreadable record when one license string fails to parse' do
    rights = rights_answering do |title|
      reply([page(title, license: title == 'File:Bad.jpg' ? '&#55296;' : 'CC BY 4.0')])
    end

    found = rights.call_many(['Bad.jpg', 'Good.jpg'])

    expect(found).to eq('Good.jpg' => { license: 'CC BY 4.0', license_url: '' })
    expect(event_names).to eq(['commons_rights_unexpected_page'])
  end

  it 'keeps asking for the other files when one request fails' do
    rights = rights_answering do |title|
      raise FriendlyPhotos::RequestError, 'http_504' if title == 'File:Slow.jpg'

      reply([page(title, license: 'CC BY 4.0')])
    end

    expect(rights.call_many(['Slow.jpg', 'Good.jpg']).keys).to eq(['Good.jpg'])
    expect(event_names).to eq(['commons_rights_lookup_failed'])
  end

  # Each request is shorter than the limit and the three together are longer,
  # so only a limit on the total can stop them.
  it 'stops at one total time limit and keeps what was answered in time' do
    stub_const("#{described_class}::TIME_LIMIT", 1.0)
    rights = rights_answering do |title|
      sleep 0.6
      reply([page(title, license: 'CC BY 4.0')])
    end

    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    found = rights.call_many(['One.jpg', 'Two.jpg', 'Three.jpg'])
    took = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

    expect(found.keys).to eq(['One.jpg'])
    expect(asked).to eq(['File:One.jpg', 'File:Two.jpg'])
    expect(took).to be < 1.5
    expect(event_names).to eq(['commons_rights_lookup_failed'])
    expect(events.first[:error]).to be_a(Timeout::Error)
  end

  it 'treats a license value that is not text as missing, so the file gets no rights' do
    metas = {
      'File:Object.jpg' => { 'LicenseShortName' => { 'value' => {} }, 'LicenseUrl' => { 'value' => [] } },
      'File:Number.jpg' => { 'LicenseShortName' => { 'value' => 4 } }
    }
    rights = rights_answering { |title| reply([page(title, license: 'CC BY 4.0', meta: metas[title])]) }

    found = rights.call_many(['Good.jpg', 'Object.jpg', 'Number.jpg'])

    expect(found).to eq('Good.jpg' => { license: 'CC BY 4.0', license_url: '' })
  end
end
