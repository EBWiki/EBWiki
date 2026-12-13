# frozen_string_literal: true

require 'rails_helper'
require 'news_suggestions'

RSpec.describe NewsSuggestions::Gdelt::Source do
  let(:response_class) { NewsSuggestions::Gdelt::HttpClient::Response }
  let(:calls) { [] }
  let(:pacer) { instance_double(NewsSuggestions::Gdelt::Pacer) }
  let(:http) { instance_double(NewsSuggestions::Gdelt::HttpClient) }
  let(:now) { Time.utc(2026, 12, 13, 12, 0, 0) }
  let(:ticks) { [0.0] }
  let(:source) do
    described_class.new(http: http, pacer: pacer,
                        clock: described_class::Clock.new(now: -> { now }, monotonic: -> { ticks.first }))
  end
  let(:article_body) do
    { articles: [{ url: 'https://a.example/1', title: 'Story', seendate: '20261201T000000Z' }] }.to_json
  end

  def reply(code, body, headers = {})
    response_class.new(code: code, body: body, headers: headers)
  end

  before do
    allow(pacer).to receive(:run) do |&request|
      calls << :wait
      request.call
    end
    allow(pacer).to receive(:cooldown)
    allow(pacer).to receive(:interval).and_return(5.0)
  end

  it 'returns the candidates from a 200 reply, after waiting its turn' do
    allow(http).to receive(:get) do |url|
      calls << url
      reply(200, article_body)
    end

    result = source.call('"A B" C')

    expect(calls.first).to eq(:wait)
    expect(calls.last).to include('query=%22A+B%22+C')
    expect(result).to have_attributes(status: :ok, query: '"A B" C', error: nil)
    expect(result.candidates.map(&:url)).to eq(['https://a.example/1'])
  end

  it 'reports an empty object as an answered search with no candidates' do
    allow(http).to receive(:get).and_return(reply(200, '{}'))

    expect(source.call('x')).to have_attributes(status: :ok, candidates: [])
  end

  it 'reports a 429 as throttled, not as no results, without parsing the text body' do
    allow(http).to receive(:get)
      .and_return(reply(429, 'Please limit requests to one every 5 seconds'))

    result = source.call('x')

    expect(result).to have_attributes(status: :throttled, candidates: [], retry_after: 5.0)
    expect(result.ok?).to be(false)
    expect(pacer).to have_received(:cooldown).with(5.0)
  end

  # Header => [cooldown set, delay reported]. The reported delay is never
  # below the 5-second interval the pacer keeps after a request finishes.
  {
    ['30'] => [30.0, 30.0], '010' => [10.0, 10.0], '2.5' => [2.5, 5.0], '0' => [0.0, 5.0],
    'Sun, 13 Dec 2026 12:00:45 GMT' => [45.0, 45.0], 'Sun, 13 Dec 2026 11:00:00 GMT' => [0.0, 5.0],
    'soon' => [5.0, 5.0], '-3' => [5.0, 5.0], '9' * 400 => [5.0, 5.0]
  }.each do |header, (held, reported)|
    it "holds later requests #{held}s for Retry-After #{header.inspect[0, 40]}" do
      allow(http).to receive(:get).and_return(reply(429, 'slow down', 'Retry-After' => header))

      expect(source.call('x').retry_after).to eq(reported)
      expect(pacer).to have_received(:cooldown).with(held)
    end
  end

  it 'makes the next phrase wait out the whole Retry-After, counted from the 429' do
    clock = [0.0]
    sleeps = []
    waiter = lambda do |_ready, _lock, seconds|
      sleeps << seconds
      clock[0] += seconds
    end
    real_pacer = NewsSuggestions::Gdelt::Pacer.new(clock: -> { clock.first }, waiter: waiter)
    allow(http).to receive(:get) do
      clock[0] += 5 # the reply takes 5 seconds to arrive
      reply(429, 'slow down', 'retry-after' => ['30'])
    end
    paced = described_class.new(http: http, pacer: real_pacer,
                                clock: described_class::Clock.new(now: -> { now }, monotonic: -> { 0.0 }))

    paced.call('first')
    paced.call('second')

    expect(sleeps).to eq([30.0])
  end

  it 'reports other status codes as failed' do
    allow(http).to receive(:get).and_return(reply(500, 'oops'))

    expect(source.call('x')).to have_attributes(status: :failed, error: 'HTTP 500')
  end

  it 'reports a 200 reply that is not a JSON object as failed' do
    allow(http).to receive(:get).and_return(reply(200, '<html>maintenance</html>'))

    expect(source.call('x')).to have_attributes(status: :failed, error: /not JSON/)
  end

  it 'keeps searching after a corrupt compressed reply' do
    allow(http).to receive(:get).and_invoke(
      ->(_) { raise Zlib::DataError }, ->(_) { reply(200, article_body) }
    )

    expect(source.call('first')).to have_attributes(status: :failed, error: /Zlib::DataError/)
    expect(source.call('next').status).to eq(:ok)
  end

  it 'reports network failures as failed instead of raising' do
    allow(http).to receive(:get).and_raise(Net::OpenTimeout, 'execution expired')

    expect(source.call('x')).to have_attributes(status: :failed, error: /Net::OpenTimeout/)
  end

  it 'returns throttled at once, without a request, while a long cooldown runs' do
    allow(pacer).to receive(:run).and_raise(NewsSuggestions::Gdelt::Pacer::Busy.new(3600.0))
    allow(http).to receive(:get)

    expect(source.call('x')).to have_attributes(status: :throttled, retry_after: 3600.0)
    expect(http).not_to have_received(:get)
  end

  [Zlib::DataError.new('invalid stored block lengths'),
   NewsSuggestions::Gdelt::HttpClient::TooLarge.new('reply larger than 10 bytes'),
   NewsSuggestions::Gdelt::HttpClient::DeadlineExceeded.new('reply took longer than 30s')].each do |error|
    it "reports #{error.class.name.split('::').last} as failed for that phrase only" do
      allow(http).to receive(:get).and_raise(error)

      expect(source.call('x')).to have_attributes(status: :failed, error: error.class.name)
    end
  end

  it 'rejects a blank phrase without taking a turn' do
    expect(source.call('  ')).to have_attributes(status: :failed, error: 'blank query')
    expect(pacer).not_to have_received(:run)
  end

  it 'records the hold even if the request deadline interrupts the callback' do
    allow(pacer).to receive(:cooldown) do
      Thread.current.raise(NewsSuggestions::Gdelt::HttpClient::DeadlineExceeded)
    end
    allow(http).to receive(:get) do |_url, &on_headers|
      on_headers.call(429, 'retry-after' => ['30'])
    end

    expect(source.call('x')).to have_attributes(status: :throttled, retry_after: 30.0)
  end

  it 'keeps the 429 cooldown when the 429 body then fails to read' do
    allow(http).to receive(:get) do |_url, &on_headers|
      on_headers.call(429, 'retry-after' => ['30'])
      raise NewsSuggestions::Gdelt::HttpClient::TooLarge, 'reply larger than 2000000 bytes'
    end

    expect(source.call('x')).to have_attributes(status: :throttled, retry_after: 30.0)
    expect(pacer).to have_received(:cooldown).with(30.0).once
  end

  it 'sets the 429 cooldown once when both the headers and the reply arrive' do
    allow(http).to receive(:get) do |_url, &on_headers|
      on_headers.call(429, 'retry-after' => ['30'])
      reply(429, 'slow down', 'retry-after' => ['30'])
    end

    expect(source.call('x')).to have_attributes(status: :throttled, retry_after: 30.0)
    expect(pacer).to have_received(:cooldown).with(30.0).once
  end

  [Net::HTTPHeaderSyntaxError.new('wrong Content-Length format'),
   Net::HTTPClientException.new('407 "Proxy Authentication Required"', nil)].each do |error|
    it "reports #{error.class.name} as failed for that phrase only" do
      allow(http).to receive(:get).and_raise(error)

      expect(source.call('x')).to have_attributes(status: :failed, error: /#{error.class.name}/)
    end
  end

  it 'reports the wait still left after the 429 body took time to read' do
    allow(http).to receive(:get) do |_url, &on_headers|
      on_headers.call(429, 'retry-after' => ['30'])
      ticks[0] += 4 # reading the body takes 4 seconds
      reply(429, 'slow down', 'retry-after' => ['30'])
    end

    expect(source.call('x')).to have_attributes(status: :throttled, retry_after: 26.0)
    expect(pacer).to have_received(:cooldown).with(30.0).once
  end

  it 'reports at least the pacing interval when the body outlasts the hold' do
    allow(http).to receive(:get) do |_url, &on_headers|
      on_headers.call(429, 'retry-after' => ['5'])
      ticks[0] += 6 # the body takes longer than the 5-second hold
      reply(429, 'slow down', 'retry-after' => ['5'])
    end

    expect(source.call('x')).to have_attributes(status: :throttled, retry_after: 5.0)
  end

  it 'rounds a fractional wait up, so the reported delay is never early' do
    allow(http).to receive(:get).and_return(reply(429, 'slow down', 'retry-after' => ['30.0004']))

    expect(source.call('x').retry_after).to eq(30.001)
  end

  it 'reports a huge finite Retry-After as it is, instead of failing to round it' do
    huge = "1#{'0' * 307}" # 1e307 seconds; times 1000 is past Float::MAX
    allow(http).to receive(:get).and_return(reply(429, 'slow down', 'retry-after' => [huge]))

    result = source.call('x')

    expect(result).to have_attributes(status: :throttled, retry_after: 1e307)
    expect(pacer).to have_received(:cooldown).with(1e307)
  end

  it 'holds for the default wait when a 429 broke the header limit before it was handed over' do
    allow(http).to receive(:get)
      .and_raise(NewsSuggestions::Gdelt::HttpClient::TooLarge.new('headers larger than 65536 bytes', status: 429))

    expect(source.call('x')).to have_attributes(status: :throttled, retry_after: 5.0)
    expect(pacer).to have_received(:cooldown).with(5.0).once
  end

  it 'still reports other limit failures as failed' do
    allow(http).to receive(:get)
      .and_raise(NewsSuggestions::Gdelt::HttpClient::TooLarge.new('headers larger than 65536 bytes', status: 200))

    expect(source.call('x')).to have_attributes(status: :failed)
    expect(pacer).not_to have_received(:cooldown)
  end

  it 'counts a stalled 429 hold from when its Retry-After seconds arrived' do
    allow(http).to receive(:get).and_raise(
      NewsSuggestions::Gdelt::HttpClient::RateLimitedReply.new('broke off', status: 429, retry_after: '30',
                                                               retry_after_age: 12.0)
    )

    expect(source.call('x')).to have_attributes(status: :throttled, retry_after: 18.0)
    expect(pacer).to have_received(:cooldown).with(18.0)
  end

  it 'does not shorten a stalled 429 hold given as an HTTP date' do
    allow(http).to receive(:get).and_raise(
      NewsSuggestions::Gdelt::HttpClient::RateLimitedReply.new('broke off', status: 429,
                                                               retry_after: (now + 30).httpdate,
                                                               retry_after_age: 12.0)
    )

    expect(source.call('x')).to have_attributes(status: :throttled, retry_after: 30.0)
    expect(pacer).to have_received(:cooldown).with(30.0)
  end

  it 'counts a completed 429 hold from when its Retry-After seconds arrived' do
    allow(http).to receive(:get) do |_url, &on_headers|
      on_headers.call(429, { 'retry-after' => ['30'] }, 12.0)
      reply(429, 'slow down', 'retry-after' => ['30'])
    end

    expect(source.call('x')).to have_attributes(status: :throttled, retry_after: 18.0)
    expect(pacer).to have_received(:cooldown).with(18.0).once
  end

  it 'does not age the default hold when the Retry-After seconds are too large to read' do
    allow(pacer).to receive(:interval).and_return(1.0)
    allow(http).to receive(:get).and_raise(
      NewsSuggestions::Gdelt::HttpClient::RateLimitedReply.new('broke off', status: 429, retry_after: '9' * 400,
                                                               retry_after_age: 6.0)
    )

    expect(source.call('x')).to have_attributes(status: :throttled, retry_after: 5.0)
    expect(pacer).to have_received(:cooldown).with(5.0)
  end
end
