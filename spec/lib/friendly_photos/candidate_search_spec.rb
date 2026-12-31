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

  def mediawiki_error(code)
    {
      'error' => {
        'code' => code,
        'info' => 'The search for Jane Doe Albany failed upstream.'
      },
      'servedby' => 'mw-api-ext'
    }
  end

  it 'reports a Wikipedia error reply instead of treating it as an empty search' do
    hits = search(
      base_responses.merge(
        wikipedia: mediawiki_error('cirrussearch-query-too-long'),
        commons: fixture('commons_search_public_domain.json')
      )
    )

    expect(hits.map(&:title)).to include('File:Jane_Doe_archive.jpg')
    expect(events).to include(
      hash_including(
        'event' => 'friendly_photos_source_search_failed',
        'provider' => 'wikipedia',
        'error_class' => 'FriendlyPhotos::RequestError',
        'error_message' => 'mediawiki_cirrussearch-query-too-long'
      )
    )
    expect(logger.lines.join).not_to include('Jane', 'upstream')
  end

  it 'reports a Commons error reply instead of treating it as an empty search' do
    search(base_responses.merge(commons: mediawiki_error('internal_api_error_DBQueryError')))

    expect(events).to include(
      hash_including(
        'event' => 'friendly_photos_source_search_failed',
        'provider' => 'wikimedia_commons',
        'error_message' => 'mediawiki_internal_api_error_DBQueryError'
      )
    )
    expect(logger.lines.join).not_to include('Jane', 'upstream')
  end

  def busy_search(commons_replies)
    waits = []
    failed = []
    replies = commons_replies.dup
    http = FakeHttp.new do |url, params|
      next body_for(base_responses, url, params) unless route(url, params) == :commons

      reply = replies.shift
      raise reply if reply.is_a?(Exception)

      reply
    end
    hits = described_class.new(name: 'Jane Doe', http: http, reporter: reporter, sleeper: waits.method(:push))
                          .call { |provider| failed << provider }
    { hits: hits, failed: failed, waits: waits }
  end

  def busy
    mediawiki_error('cirrussearch-too-busy-error')
  end

  it 'tries a busy Commons search again and keeps what it then finds' do
    result = busy_search([busy, FriendlyPhotos::RequestError.new('http_429'),
                          fixture('commons_search_public_domain.json')])

    expect(result[:hits].map(&:title)).to include('File:Jane_Doe_archive.jpg')
    expect(result[:failed]).to be_empty
    expect(result[:waits]).to eq([1, 3])
  end

  it 'names Commons as failed when it is still busy on the third try' do
    result = busy_search([busy, busy, busy])

    expect(result[:failed]).to eq(['wikimedia_commons'])
    expect(result[:waits]).to eq([1, 3])
    expect(result[:hits].map(&:source)).to include('wikipedia')
    expect(events.count { |event| event['provider'] == 'wikimedia_commons' }).to eq(1)
  end

  it 'does not repeat a Commons search that failed for another reason' do
    result = busy_search([FriendlyPhotos::RequestError.new('network_error')])

    expect(result[:failed]).to eq(['wikimedia_commons'])
    expect(result[:waits]).to be_empty
  end

  def openverse_result(url, title)
    {
      'url' => url, 'title' => title, 'license' => 'by', 'creator' => 'A. Neighbor',
      'license_url' => 'https://creativecommons.org/licenses/by/4.0/',
      'foreign_landing_url' => 'https://www.flickr.com/photos/neighbor/1'
    }
  end

  it 'keeps only Openverse results the finder can show, up to six' do
    unusable = [
      openverse_result('https://images.rawpixel.com/portrait.jpg', 'Rawpixel portrait'),
      openverse_result('https://images.metmuseum.org/portrait.jpg', 'Museum portrait')
    ]
    usable = (1..7).map do |n|
      url = "https://live.staticflickr.com/65535/#{n}_portrait.jpg"
      openverse_result(url, "Jane Doe Flickr portrait #{n}")
    end
    http = FakeHttp.new do |url, params|
      body_for(base_responses.merge(openverse: { 'results' => unusable + usable }), url, params)
    end

    hits = described_class.new(
      name: 'Jane Doe', city: 'Albany', http: http, reporter: reporter
    ).call
    openverse = hits.select { |hit| hit.source == 'openverse' }

    expect(openverse.map(&:title)).to eq((1..6).map { |n| "Jane Doe Flickr portrait #{n}" })
    openverse_call = http.calls.find { |call| host_name(call[:url]) == 'api.openverse.org' }
    expect(openverse_call[:params][:page_size]).to eq('20')
  end

  def openverse_search(results)
    http = FakeHttp.new do |url, params|
      body_for(base_responses.merge(openverse: { 'results' => results }), url, params)
    end
    described_class.new(name: 'Jane Doe', http: http, reporter: reporter).call
                   .select { |hit| hit.source == 'openverse' }
  end

  it 'finds a matching Openverse picture listed after six unrelated ones' do
    results = (1..6).map do |n|
      openverse_result("https://live.staticflickr.com/65535/#{n}_hall.jpg", "City hall #{n}")
    end
    results << openverse_result('https://live.staticflickr.com/65535/7_portrait.jpg', 'Jane Doe portrait')

    expect(openverse_search(results).map(&:title)).to eq(['Jane Doe portrait'])
  end

  it 'does not take a name that appears only in a link query or fragment' do
    result = openverse_result('https://live.staticflickr.com/65535/1_hall.jpg?ref=Jane_Doe', 'City hall')
    result['foreign_landing_url'] = 'https://www.flickr.com/photos/neighbor/1?utm_campaign=Jane_Doe#Jane_Doe'

    expect(openverse_search([result])).to be_empty
  end

  it 'does not take a name that appears only in a folder of an address' do
    result = openverse_result('https://live.staticflickr.com/Jane_Doe/1234.jpg', 'City hall')
    result['foreign_landing_url'] = 'https://www.flickr.com/photos/jane_doe/1234'

    expect(openverse_search([result])).to be_empty
  end

  it 'names Wikipedia and Commons as failed when their replies cannot be read' do
    failed = []
    reply = { 'detail' => 'unavailable' }
    http = FakeHttp.new do |url, params|
      body_for(base_responses.merge(wikipedia: reply, commons: reply), url, params)
    end
    described_class.new(name: 'Jane Doe', http: http, reporter: reporter).call { |provider| failed << provider }

    expect(failed).to eq(%w[wikipedia wikimedia_commons])
  end

  it 'names Openverse as failed when its reply has no result list' do
    failed = []
    http = FakeHttp.new do |url, params|
      body_for(base_responses.merge(openverse: { 'detail' => 'Service unavailable' }), url, params)
    end
    described_class.new(name: 'Jane Doe', http: http, reporter: reporter).call { |provider| failed << provider }

    expect(failed).to eq(['openverse'])
  end

  def wikipedia_page(title, file)
    wikipedia = fixture('wikipedia_pageimages.json')
    page = wikipedia['query']['pages']['42']
    page['title'] = title
    page['fullurl'] = "https://en.wikipedia.org/wiki/#{title.tr(' ', '_')}"
    page['pageimage'] = file
    page['original']['source'] = "https://upload.wikimedia.org/wikipedia/commons/1/1a/#{file}"
    wikipedia
  end

  it 'leaves out a page that does not name the person' do
    election = wikipedia_page('2020 Albany mayoral election', 'Albany_city_hall.jpg')
    hits = search(base_responses.merge(wikipedia: election))

    expect(hits).to be_empty
  end

  it 'leaves out a page about another person who shares the first name' do
    other = wikipedia_page('Jane Austen', 'Jane_Austen.jpg')
    hits = search(base_responses.merge(wikipedia: other))

    expect(hits).to be_empty
  end

  it 'keeps a page whose title adds a middle name to the full name' do
    middle = wikipedia_page('Killing of Jane Q. Doe', 'Memorial.jpg')
    hits = search(base_responses.merge(wikipedia: middle))

    expect(hits.map(&:title)).to eq(['Killing of Jane Q. Doe'])
  end

  it 'does not take a name that appears only in a description' do
    commons = same_portrait(description: 'Jane Doe at a rally',
                            url: 'https://upload.wikimedia.org/wikipedia/commons/2/2b/Rally.jpg')
    commons['query']['pages']['200']['title'] = 'File:Rally.jpg'
    commons['query']['pages']['200']['imageinfo'][0]['descriptionurl'] =
      'https://commons.wikimedia.org/wiki/File:Rally.jpg'
    hits = search(base_responses.merge(wikipedia: { 'query' => { 'pages' => {} } }, commons: commons))

    expect(hits).to be_empty
  end

  it 'searches nothing when the name is a single word' do
    http = FakeHttp.new { |url, params| body_for(base_responses, url, params) }
    hits = described_class.new(name: 'Jane', http: http, reporter: reporter).call

    expect(hits).to be_empty
    expect(http.calls).to be_empty
  end

  it 'keeps other portraits when Wikipedia itself fails' do
    hits = search(
      base_responses.merge(
        wikipedia: FriendlyPhotos::RequestError.new('network_error'),
        commons: fixture('commons_search_public_domain.json')
      )
    )

    expect(hits.map(&:title)).to include('File:Jane_Doe_archive.jpg')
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
    booking = hits.find { |hit| hit.title == 'File:Jane_Doe_archive.jpg' }

    expect(booking.likely_mugshot).to be(true)
  end

  it 'lists a flagged booking photo after every portrait that is not flagged' do
    wikipedia = fixture('wikipedia_pageimages.json')
    wikipedia['query']['pages']['42']['title'] = 'Jane Doe booking photo'
    commons = fixture('commons_search_public_domain.json')
    hits = search(base_responses.merge(wikipedia: wikipedia, commons: commons))

    expect(hits.map(&:likely_mugshot)).to eq([false, true])
    expect(hits.first.title).to eq('File:Jane_Doe_archive.jpg')
  end

  it 'does not borrow Commons rights for a file that Wikipedia hosts itself' do
    wikipedia = fixture('wikipedia_pageimages.json')
    wikipedia['query']['pages']['42']['original']['source'] =
      'https://upload.wikimedia.org/wikipedia/en/1/1a/Jane_Doe_portrait.jpg'
    http = FakeHttp.new { |url, params| body_for(base_responses.merge(wikipedia: wikipedia), url, params) }
    hits = described_class.new(
      name: 'Jane Doe', city: 'Albany', http: http, reporter: reporter
    ).call
    local = hits.find { |hit| hit.source == 'wikipedia' }

    expect(local.license).to eq('Wikipedia page image')
    expect(local.license_url).to be_nil
    expect(http.calls.none? { |call| call[:params][:titles] }).to be(true)
  end

  it 'keeps a booking flag when the same image also arrives without that wording' do
    hits = search(base_responses.merge(commons: same_portrait(description: 'County jail booking photo')))
    portrait_url = 'https://upload.wikimedia.org/wikipedia/commons/1/1a/Jane_Doe_portrait.jpg'
    portrait = hits.find { |hit| hit.image_url == portrait_url }

    expect(hits.count { |hit| hit.image_url == portrait.image_url }).to eq(1)
    expect(portrait.likely_mugshot).to be(true)
  end

  it 'merges Wikipedia and Commons copies whose URLs differ only in utm tracking parameters' do
    portrait_url = 'https://upload.wikimedia.org/wikipedia/commons/1/1a/Jane_Doe_portrait.jpg'
    wikipedia = JSON.parse(
      fixture('wikipedia_pageimages.json').to_json
        .gsub(portrait_url, "#{portrait_url}?utm_source=en.wikipedia.org")
    )
    commons = same_portrait(
      description: 'County jail booking photo',
      url: "#{portrait_url}?utm_source=commons.wikimedia.org"
    )

    hits = search(base_responses.merge(wikipedia: wikipedia, commons: commons))
    copies = hits.select { |hit| hit.image_url.start_with?(portrait_url) }

    expect(copies.size).to eq(1)
    expect(copies.first.likely_mugshot).to be(true)
  end

  it 'keeps other query parameters apart when grouping Wikimedia uploads' do
    search_instance = described_class.new(name: 'Jane Doe', http: nil, reporter: reporter)
    url = 'https://upload.wikimedia.org/a.jpg?page=2&utm_medium=x'
    other = 'https://images.example.org/a.jpg?utm_source=x'

    expect(search_instance.send(:file_identity, url)).to eq('https://upload.wikimedia.org/a.jpg?page=2')
    expect(search_instance.send(:file_identity, other)).to eq(other)
  end

  it 'keeps Commons rights when the Wikipedia copy of the same image has none' do
    hits = search(
      base_responses.merge(
        rights: fixture('commons_rights_empty.json'),
        commons: same_portrait(license: 'CC BY 4.0', license_url: 'https://creativecommons.org/licenses/by/4.0/')
      )
    )
    portrait = hits.find { |hit| hit.image_url.end_with?('Jane_Doe_portrait.jpg') }

    expect(portrait.license).to eq('CC BY 4.0')
    expect(portrait.license_url).to eq('https://creativecommons.org/licenses/by/4.0/')
  end

  it 'prefers a copy with a rights link over one with only a license name' do
    search_instance = described_class.new(name: 'Jane Doe', http: nil, reporter: reporter)
    url = 'https://upload.wikimedia.org/wikipedia/commons/1/1a/Jane_Doe_portrait.jpg'
    label_only = FriendlyPhotos::Hit.new(source: 'Wikimedia Commons', image_url: url, license: 'CC BY 4.0')
    linked = FriendlyPhotos::Hit.new(
      source: 'Openverse', image_url: url, license: 'CC BY 4.0',
      license_url: 'https://creativecommons.org/licenses/by/4.0/'
    )

    [[label_only, linked], [linked, label_only]].each do |order|
      expect(search_instance.send(:prepare, order).map(&:source)).to eq(['Openverse'])
    end
  end

  it 'drops a Commons audio file' do
    commons = fixture('commons_search_public_domain.json')
    commons['query']['pages']['200']['imageinfo'][0]['mime'] = 'audio/ogg'
    hits = search(base_responses.merge(wikipedia: { 'query' => { 'pages' => {} } }, commons: commons))

    expect(hits.map(&:title)).not_to include('File:Jane_Doe_archive.jpg')
  end

  def same_portrait(description: 'Jane Doe', license: 'Public domain', license_url: nil,
                    url: 'https://upload.wikimedia.org/wikipedia/commons/1/1a/Jane_Doe_portrait.jpg')
    commons = fixture('commons_search_public_domain.json')
    page = commons['query']['pages']['200']
    info = page['imageinfo'][0]
    page['title'] = 'File:Jane_Doe_portrait.jpg'
    info['url'] = url
    info['extmetadata']['ImageDescription'] = { 'value' => description }
    info['extmetadata']['LicenseShortName'] = { 'value' => license }
    info['extmetadata']['LicenseUrl'] = { 'value' => license_url } if license_url
    commons
  end

  def events
    logger.lines.map { |line| JSON.parse(line) }
  end

  describe 'matching the case place and date' do
    # Every person, place and event here is made up.
    def page(id, title, extract)
      {
        'pageid' => id, 'title' => title, 'extract' => extract,
        'fullurl' => "https://en.wikipedia.org/wiki/#{id}",
        'original' => { 'source' => "https://upload.wikimedia.org/wikipedia/en/a/ab/Jane_Roe_#{id}.jpg" }
      }
    end

    let(:other_person) do
      page(1, 'Jane Roe (violinist)', 'Jane Roe (born 1961) is a violinist from Lakewood.')
    end
    let(:same_person) do
      page(2, 'Shooting of Jane Roe', 'Jane Roe was shot in Springfield, Ohio, in 2015.')
    end
    let(:responses) do
      pages = { '1' => other_person, '2' => same_person }
      base_responses.merge(wikipedia: { 'batchcomplete' => '', 'query' => { 'pages' => pages } })
    end

    def roe_search(http, year: 2015)
      described_class.new(name: 'Jane Roe', city: 'Springfield', state: 'Ohio', year: year,
                          http: http, reporter: reporter).call
    end

    def fake_http
      FakeHttp.new { |url, params| body_for(responses, url, params) }
    end

    it 'lists the match first and keeps the same-name page as unconfirmed' do
      hits = roe_search(fake_http)

      expect(hits.map { |hit| [hit.title, hit.case_match] })
        .to eq([['Shooting of Jane Roe', true], ['Jane Roe (violinist)', false]])
    end

    it 'confirms nothing without the year of the case date' do
      expect(roe_search(fake_http, year: nil).map(&:case_match)).to eq([false, false])
    end

    it 'asks Wikipedia for the introduction of each page' do
      http = fake_http
      roe_search(http)
      call = http.calls.find { |made| host_name(made[:url]) == 'en.wikipedia.org' }

      expect(call[:params]).to include(prop: 'pageimages|info|extracts', exintro: '1',
                                       explaintext: '1', exlimit: 'max')
    end

    it 'keeps a match that arrives after six unconfirmed Openverse results' do
      others = (1..6).map do |n|
        openverse_result("https://live.staticflickr.com/1/#{n}.jpg", "Jane Roe portrait #{n}")
      end
      match = openverse_result('https://live.staticflickr.com/1/7.jpg', 'Jane Roe vigil, Ohio 2015')
      responses[:openverse] = { 'results' => others + [match] }

      openverse = roe_search(fake_http).select { |hit| hit.source == 'openverse' }

      expect(openverse.size).to eq(6)
      expect(openverse.first.title).to eq('Jane Roe vigil, Ohio 2015')
    end

    it 'does not piece a match together from two copies of one picture' do
      url = 'https://upload.wikimedia.org/wikipedia/commons/a/ab/Jane_Roe.jpg'
      wiki = page(3, 'Jane Roe', 'Jane Roe lived in Springfield.')
      wiki['original']['source'] = url
      info = { 'url' => url, 'mime' => 'image/jpeg',
               'extmetadata' => { 'ImageDescription' => { 'value' => 'Jane Roe in 2015' } } }
      responses[:wikipedia] = { 'batchcomplete' => '', 'query' => { 'pages' => { '3' => wiki } } }
      responses[:commons] = {
        'batchcomplete' => '',
        'query' => { 'pages' => { '4' => { 'title' => 'File:Jane_Roe.jpg', 'imageinfo' => [info] } } }
      }

      expect(roe_search(fake_http).map(&:case_match)).to eq([false])
    end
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
