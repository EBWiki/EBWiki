# frozen_string_literal: true

require 'rails_helper'
require 'news_suggestions'

# Integration: the real Net::HTTP client against WebMock, no live network.
RSpec.describe NewsSuggestions::Gdelt::HttpClient do
  let(:url) { 'https://api.gdeltproject.org/api/v2/doc/doc?query=x&mode=artlist' }

  it 'returns the status code, body and lowercase headers' do
    stub_request(:get, url).to_return(status: 429, body: 'slow down',
                                      headers: { 'Retry-After' => '7' })

    response = described_class.new.get(url)

    expect(response).to have_attributes(code: 429, body: 'slow down')
    expect(response.headers['retry-after']).to eq(['7'])
  end

  it 'raises network failures for the caller to handle' do
    stub_request(:get, url).to_timeout

    expect { described_class.new.get(url) }.to raise_error(Net::OpenTimeout)
  end

  it 'connects directly even when a proxy is set in the environment' do
    saved = ENV.slice('http_proxy', 'https_proxy', 'HTTP_PROXY', 'HTTPS_PROXY')
    %w[http_proxy https_proxy HTTP_PROXY HTTPS_PROXY].each { |name| ENV[name] = 'http://proxy.example:3128' }

    connection = described_class.new.send(:connection, URI.parse(url))

    expect(connection.proxy?).to be(false)
  ensure
    %w[http_proxy https_proxy HTTP_PROXY HTTPS_PROXY].each { |name| ENV[name] = saved[name] }
  end

  it 'gives a broken-off 429 the age of the Retry-After it had read' do
    seen = NewsSuggestions::Gdelt::SocketLimits::ReplySeen.new(429, '30', 88.0)

    error = NewsSuggestions::Gdelt::Handoff.broken(Net::ReadTimeout.new, seen, 100.0)

    expect(error).to have_attributes(retry_after: '30', retry_after_age: 12.0)
  end

  it 'raises a bad URL as such, not as an error from its own cleanup' do
    expect { described_class.new.get('http://bad host/') }.to raise_error(URI::InvalidURIError)
  end

  it 'turns off the automatic retry, so every request goes through the pacer' do
    connection = described_class.new.send(:connection, URI.parse(url))

    expect(connection.max_retries).to eq(0)
    expect(connection.ignore_eof).to be(false)
    expect(connection).to have_attributes(open_timeout: 10, read_timeout: 10, use_ssl?: true)
  end

  it 'stops reading a reply larger than max_bytes' do
    stub_request(:get, url).to_return(status: 200, body: 'x' * 11)

    expect { described_class.new(max_bytes: 10).get(url) }
      .to raise_error(described_class::TooLarge, /10 bytes/)
  end

  it 'gives up on a server that is slow to send its headers, at the deadline' do
    stub_request(:get, url).to_return do
      sleep 2
      { status: 200, body: '{}' }
    end
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    expect { described_class.new(deadline: 0.2).get(url) }
      .to raise_error(described_class::DeadlineExceeded, /0.2s/)
    expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 1.5
  end

  it 'hands over the status and headers before reading the body' do
    stub_request(:get, url).to_return(status: 429, body: 'x' * 50, headers: { 'Retry-After' => '30' })
    seen = []

    expect { described_class.new(max_bytes: 10).get(url) { |code, headers| seen << [code, headers['retry-after']] } }
      .to raise_error(described_class::TooLarge)
    expect(seen).to eq([[429, ['30']]])
  end

  it 'reads a reply within both limits' do
    stub_request(:get, url).to_return(status: 200, body: '{}')

    expect(described_class.new(max_bytes: 10).get(url)).to have_attributes(code: 200, body: '{}')
  end

  it 'lets the header block finish even when the deadline passes during it' do
    stub_request(:get, url).to_return(status: 429, body: 'slow down', headers: { 'Retry-After' => '30' })
    handled = []
    begin
      described_class.new(deadline: 0.1).get(url) do |code, _headers|
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        nil while Process.clock_gettime(Process::CLOCK_MONOTONIC) - started < 0.3
        handled << code
      end
    rescue described_class::DeadlineExceeded
      nil # the deadline may land on the next blocking read; the block still finished
    end

    expect(handled).to eq([429])
  end

  context 'when CPU-only steps run past the deadline' do
    # The fake clock jumps past the deadline at the given call; the timeout
    # itself never fires because nothing blocks.
    def client_late_at(call_number)
      calls = 0
      described_class.new(deadline: 30, clock: lambda {
        calls += 1
        calls >= call_number ? 100.0 : 0.0
      })
    end

    it 'refuses a buffered reply that finished after the deadline' do
      stub_request(:get, url).to_return(status: 200, body: '{}')

      expect { client_late_at(3).get(url) }.to raise_error(described_class::DeadlineExceeded)
    end

    it 'stops after a header block that ran past the deadline, once the block is done' do
      stub_request(:get, url).to_return(status: 429, body: 'slow down', headers: { 'Retry-After' => '30' })
      seen = []

      expect { client_late_at(2).get(url) { |code, _| seen << code } }
        .to raise_error(described_class::DeadlineExceeded)
      expect(seen).to eq([429])
    end

    it 'refuses a late reply before handing its headers to the block, unless it is a 429' do
      stub_request(:get, url).to_return(status: 200, body: '{}')
      seen = []

      expect { client_late_at(2).get(url) { |code, _| seen << code } }
        .to raise_error(described_class::DeadlineExceeded)
      expect(seen).to eq([])
    end

    it 'returns a reply that finished in time' do
      stub_request(:get, url).to_return(status: 200, body: '{}')

      expect(client_late_at(99).get(url)).to have_attributes(code: 200, body: '{}')
    end
  end

  # Socket-level: a real loopback server, so Net::HTTP's own reading,
  # framing and gzip decoding are exercised rather than WebMock's.
  context 'with oversized response headers' do
    let(:big) { { 'X-Padding' => 'x' * 2000 } }

    it 'refuses them before the block sees a normal reply' do
      stub_request(:get, url).to_return(status: 200, body: '{}', headers: big)
      seen = []

      expect { described_class.new(max_header_bytes: 1000).get(url) { |code, _| seen << code } }
        .to raise_error(described_class::TooLarge, /headers larger than 1000 bytes/)
      expect(seen).to eq([])
    end

    it 'still hands a 429 to the block first, so its hold is recorded' do
      stub_request(:get, url).to_return(status: 429, body: 'slow down',
                                        headers: big.merge('Retry-After' => '30'))
      seen = []

      expect { described_class.new(max_header_bytes: 1000).get(url) { |code, h| seen << [code, h['retry-after']] } }
        .to raise_error(described_class::TooLarge)
      expect(seen).to eq([[429, ['30']]])
    end
  end

  context 'with a loopback server' do
    # WebMock's adapter reads a real request's body inside Net::HTTP#request
    # even when network access is allowed, so it is switched off here and
    # these examples run the real Net::HTTP path.
    around do |example|
      WebMock.disable!
      example.run
    ensure
      WebMock.enable!
    end

    it 'runs against the real Net::HTTP class' do
      expect(Net::HTTP).to equal(WebMock::HttpLibAdapters::NetHttpAdapter::OriginalNetHTTP)
    end

    def serve(&handler)
      server = TCPServer.new('127.0.0.1', 0)
      thread = Thread.new do
        client = server.accept
        request = client.gets("\r\n\r\n")
        handler.arity == 2 ? handler.call(client, request) : handler.call(client)
      rescue IOError, SystemCallError
        nil
      ensure
        client&.close
      end
      [server, thread]
    end

    def address(server)
      "http://127.0.0.1:#{server.addr[1]}/api"
    end

    it 'gives up on a server that never sends its headers, at the deadline' do
      server, thread = serve { sleep 3 }
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      expect { described_class.new(deadline: 0.3).get(address(server)) }
        .to raise_error(described_class::DeadlineExceeded)
      expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 1.5
    ensure
      thread&.kill
      server&.close
    end

    it 'asks for the body uncompressed' do
      request = nil
      server, thread = serve do |client, raw|
        request = raw
        client.write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\n{}")
      end

      described_class.new.get(address(server))
      thread.join(1)
      expect(request).to match(/^accept-encoding: identity\r$/i)
    ensure
      server&.close
    end

    {
      'a complete gzip body' => ActiveSupport::Gzip.compress('{"articles":[]}'),
      'a gzip body cut short inside complete framing' => ActiveSupport::Gzip.compress('{"articles":[]}')[0...-8]
    }.each do |label, gzipped|
      it "refuses #{label}, since no compression was asked for" do
        server, thread = serve do |client|
          client.write("HTTP/1.1 200 OK\r\nContent-Encoding: gzip\r\n" \
                       "Content-Length: #{gzipped.bytesize}\r\n\r\n#{gzipped}")
        end

        expect { described_class.new.get(address(server)) }
          .to raise_error(Net::HTTPBadResponse, /unexpected Content-Encoding/)
      ensure
        thread&.join(1)
        server&.close
      end
    end

    it 'gives up on a stalled chunk at the deadline, cleanup included' do
      server, thread = serve do |client|
        client.write("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n5\r\nab")
        sleep 6
      end
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      expect { described_class.new(deadline: 0.3, timeout: 3).get(address(server)) }
        .to raise_error(described_class::DeadlineExceeded)
      expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 1.5
    ensure
      thread&.kill
      server&.close
    end

    it 'lets Source hold a 429 whose headers broke the limit before they were handed over' do
      server, thread = serve do |client|
        client.write("HTTP/1.1 429 Too Many Requests\r\n")
        100.times { |i| client.write("X-Line-#{i}: #{'x' * 40}\r\n") }
        sleep 3
      end
      source = NewsSuggestions::Gdelt::Source.new(
        http: described_class.new(max_header_bytes: 1000, deadline: 5),
        request: instance_double(NewsSuggestions::Gdelt::Request, url: address(server)),
        pacer: NewsSuggestions::Gdelt::Pacer.new(waiter: ->(*) {})
      )

      expect(source.call('x')).to have_attributes(status: :throttled, retry_after: 5.0)
    ensure
      thread&.kill
      server&.close
    end

    it 'keeps a 429 and its Retry-After when the headers stall before they end' do
      server, thread = serve do |client|
        client.write("HTTP/1.1 429 Too Many Requests\r\nRetry-After: 30\r\n")
        sleep 3
      end

      expect { described_class.new(deadline: 0.3).get(address(server)) }
        .to raise_error(described_class::RateLimitedReply) { |error|
          expect([error.status, error.retry_after]).to eq([429, '30'])
          expect(error.retry_after_age).to be >= 0.25
        }
    ensure
      thread&.kill
      server&.close
    end

    it 'hands a completed 429 to the block with the age of its Retry-After' do
      server, thread = serve do |client|
        client.write("HTTP/1.1 429 Too Many Requests\r\nRetry-After: 30\r\n")
        sleep 0.4
        client.write("Content-Length: 0\r\n\r\n")
      end
      ages = []

      described_class.new(deadline: 5).get(address(server)) { |_code, _headers, age| ages << age }

      expect(ages.first).to be >= 0.3
    ensure
      thread&.kill
      server&.close
    end

    it 'does not read a status-shaped chunked trailer as a 429' do
      server, thread = serve do |client|
        client.write("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n2\r\n{}\r\n0\r\n")
        client.write("HTTP/1.1 429 Slow\r\n")
        client.close
      end

      expect { described_class.new(deadline: 5).get(address(server)) }
        .to raise_error(StandardError) { |error|
          expect(error).not_to be_a(described_class::RateLimitedReply)
        }
    ensure
      thread&.kill
      server&.close
    end

    it 'refuses a 200 framed only by Content-Range before reading its body' do
      server, thread = serve do |client|
        client.write("HTTP/1.1 200 OK\r\nContent-Range: bytes 0-1/40\r\n\r\n{}, \"articles\": [1]}")
        client.close
      end

      expect { described_class.new.get(address(server)) }
        .to raise_error(Net::HTTPBadResponse, 'unexpected Content-Range')
    ensure
      thread&.kill
      server&.close
    end

    def source_for(server)
      NewsSuggestions::Gdelt::Source.new(
        http: described_class.new(deadline: 5),
        request: instance_double(NewsSuggestions::Gdelt::Request, url: address(server)),
        pacer: NewsSuggestions::Gdelt::Pacer.new(waiter: ->(*) {})
      )
    end

    {
      'a chunk size with junk after it' => "2xyz\r\n{}\r\n0\r\n\r\n",
      'a chunk without its CRLF' => "2\r\n{}XX0\r\n\r\n"
    }.each do |problem, chunks|
      it "fails the phrase for #{problem}, even though the JSON would decode" do
        server, thread = serve do |client|
          client.write("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n#{chunks}")
          client.close
        end

        expect(source_for(server).call('x')).to have_attributes(status: :failed, error: 'Net::HTTPBadResponse')
      ensure
        thread&.kill
        server&.close
      end
    end

    it 'accepts a well-formed chunked reply with a chunk extension' do
      server, thread = serve do |client|
        client.write("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n2;x=y\r\n{}\r\n0\r\n\r\n")
        client.close
      end

      expect(source_for(server).call('x')).to have_attributes(status: :ok, candidates: [])
    ensure
      thread&.kill
      server&.close
    end

    # Starts `work` in a thread, waits until the server has sent a 429's
    # status and Retry-After (and stalled), then cancels the thread the way
    # the caller's own timeout or shutdown would.
    def cancel_mid_429(how, &work)
      sent = Queue.new
      server, thread = serve do |client|
        client.write("HTTP/1.1 429 Too Many Requests\r\nRetry-After: 30\r\n")
        sent << true
        sleep 3
      end
      caller_thread = Thread.new { work.call(address(server)) }
      caller_thread.report_on_exception = false
      sent.pop
      sleep 0.2
      how == :kill ? caller_thread.kill : caller_thread.raise(Interrupt)
      begin
        caller_thread.join
      rescue Interrupt
        nil
      end
    ensure
      thread&.kill
      server&.close
    end

    %i[raise kill].each do |how|
      it "hands a 429 to the block once when the caller is cancelled (Thread##{how})" do
        handed = Queue.new
        cancel_mid_429(how) do |url|
          described_class.new(deadline: 5).get(url) { |code, headers, _age| handed << [code, headers] }
        end

        expect(handed.size).to eq(1)
        expect(handed.pop).to eq([429, { 'retry-after' => ['30'] }])
      end
    end

    it 'keeps the Retry-After hold in the pacer when the caller is cancelled mid-429' do
      ticks = [0.0]
      pacer = NewsSuggestions::Gdelt::Pacer.new(max_wait: 10, clock: -> { ticks[0] += 0.01 },
                                                waiter: ->(*) {})
      cancel_mid_429(:raise) do |url|
        NewsSuggestions::Gdelt::Source.new(
          http: described_class.new(deadline: 5), pacer: pacer,
          request: instance_double(NewsSuggestions::Gdelt::Request, url: url)
        ).call('x')
      end
      next_phrase = NewsSuggestions::Gdelt::Source.new(
        http: instance_double(described_class, get: described_class::Response.new(code: 200, body: '{}', headers: {})),
        pacer: pacer,
        request: instance_double(NewsSuggestions::Gdelt::Request, url: 'http://unused.example/')
      )

      result = next_phrase.call('y')

      expect(result.status).to eq(:throttled)
      expect(result.retry_after).to be > 25
    end

    it 'keeps the last complete Retry-After when the connection closes mid-line' do
      server, thread = serve do |client|
        client.write("HTTP/1.1 429 Too Many Requests\r\nRetry-After: 3")
        client.close
      end

      expect { described_class.new(deadline: 5).get(address(server)) }
        .to raise_error(described_class::RateLimitedReply) { |error| expect(error.retry_after).to be_nil }
    ensure
      thread&.kill
      server&.close
    end

    it 'fails the phrase for a header value with a bare CR, instead of raising ArgumentError' do
      server, thread = serve do |client|
        client.write("HTTP/1.1 200 OK\r\nX-A: a\rb\r\nContent-Length: 2\r\n\r\n{}")
        client.close
      end

      expect(source_for(server).call('x')).to have_attributes(status: :failed, error: 'Net::HTTPBadResponse')
    ensure
      thread&.kill
      server&.close
    end

    it 'fails the phrase for a malformed chunk extension' do
      server, thread = serve do |client|
        client.write("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n2;\r\n{}\r\n0\r\n\r\n")
        client.close
      end

      expect(source_for(server).call('x')).to have_attributes(status: :failed, error: 'Net::HTTPBadResponse')
    ensure
      thread&.kill
      server&.close
    end

    it 'fails the phrase when the trailers end with a bare LF' do
      server, thread = serve do |client|
        client.write("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n2\r\n{}\r\n0\r\n\n")
        client.close
      end

      expect(source_for(server).call('x')).to have_attributes(status: :failed, error: 'Net::HTTPBadResponse')
    ensure
      thread&.kill
      server&.close
    end

    it 'lets Source hold for a folded Retry-After when the 429 breaks off mid-headers' do
      server, thread = serve do |client|
        client.write("HTTP/1.1 429 Too Many Requests\r\nRetry-After:\r\n 30\r\n")
        sleep 3
      end
      source = NewsSuggestions::Gdelt::Source.new(
        http: described_class.new(deadline: 0.3),
        request: instance_double(NewsSuggestions::Gdelt::Request, url: address(server)),
        pacer: NewsSuggestions::Gdelt::Pacer.new(waiter: ->(*) {})
      )

      result = source.call('x')

      expect(result.status).to eq(:throttled)
      expect(result.retry_after).to be_between(29.0, 29.8)
    ensure
      thread&.kill
      server&.close
    end

    it 'lets Source hold for the Retry-After a stalled 429 sent, counted from its arrival' do
      server, thread = serve do |client|
        client.write("HTTP/1.1 429 Too Many Requests\r\nRetry-After: 30\r\n")
        sleep 3
      end
      source = NewsSuggestions::Gdelt::Source.new(
        http: described_class.new(deadline: 0.3),
        request: instance_double(NewsSuggestions::Gdelt::Request, url: address(server)),
        pacer: NewsSuggestions::Gdelt::Pacer.new(waiter: ->(*) {})
      )

      result = source.call('x')

      expect(result.status).to eq(:throttled)
      expect(result.retry_after).to be_between(29.0, 29.8)
    ensure
      thread&.kill
      server&.close
    end

    it 'refuses a transfer coding other than chunked' do
      server, thread = serve do |client|
        client.write("HTTP/1.1 200 OK\r\nTransfer-Encoding: gzip\r\n\r\n{}")
      end

      expect { described_class.new.get(address(server)) }
        .to raise_error(Net::HTTPBadResponse, /unsupported Transfer-Encoding/)
    ensure
      thread&.join(1)
      server&.close
    end

    # Older net-http hands this reply over and the framing check refuses it;
    # net-http 0.9 (Ruby 3.4) may already fail it while reading. Either way
    # it must not come back as a success.
    it 'refuses chunked combined with another coding' do
      server, thread = serve do |client|
        client.write("HTTP/1.1 200 OK\r\nTransfer-Encoding: gzip, chunked\r\n\r\n2\r\n{}\r\n0\r\n\r\n")
      end

      expect { described_class.new.get(address(server)) }
        .to raise_error { |error| expect(error).to be_a(Net::HTTPBadResponse).or be_a(EOFError) }
    ensure
      thread&.join(1)
      server&.close
    end

    it 'says the reply was a 429 when its headers break the limit' do
      server, thread = serve do |client|
        client.write("HTTP/1.1 429 Too Many Requests\r\n")
        100.times { |i| client.write("X-Line-#{i}: #{'x' * 40}\r\n") }
        sleep 3
      end

      expect { described_class.new(max_header_bytes: 1000, deadline: 5).get(address(server)) }
        .to raise_error(described_class::RateLimitedReply) { |error|
          expect([error.status, error.cause]).to match([429, an_instance_of(described_class::TooLarge)])
        }
    ensure
      thread&.kill
      server&.close
    end

    it 'refuses a body shorter than its Content-Length, even if it is valid JSON' do
      server, thread = serve do |client|
        client.write("HTTP/1.1 200 OK\r\nContent-Length: 100\r\n\r\n{}")
      end

      expect { described_class.new.get(address(server)) }.to raise_error(EOFError)
    ensure
      thread&.join(1)
      server&.close
    end

    {
      'a length with trailing junk' => "Content-Length: 2junk\r\n",
      'two different lengths' => "Content-Length: 2\r\nContent-Length: 3\r\n"
    }.each do |label, framing|
      it "refuses #{label}, even when the body is valid JSON" do
        server, thread = serve do |client|
          client.write("HTTP/1.1 200 OK\r\n#{framing}\r\n{}")
        end

        expect { described_class.new.get(address(server)) }
          .to raise_error(Net::HTTPBadResponse, /invalid Content-Length/)
      ensure
        thread&.join(1)
        server&.close
      end
    end

    # Older net-http hands this reply over and the framing check refuses it;
    # net-http 0.9 (Ruby 3.4) already fails it while reading. Either way it
    # must not come back as a success.
    it 'refuses a length sent together with chunked transfer encoding' do
      server, thread = serve do |client|
        client.write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\nTransfer-Encoding: chunked\r\n\r\n" \
                     "2\r\n{}\r\n0\r\n\r\n")
      end

      expect { described_class.new.get(address(server)) }
        .to raise_error { |error| expect(error).to be_a(Net::HTTPBadResponse).or be_a(EOFError) }
    ensure
      thread&.join(1)
      server&.close
    end

    it 'accepts the same length repeated with the same value' do
      server, thread = serve do |client|
        client.write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\nContent-Length: 2\r\n\r\n{}")
      end

      expect(described_class.new.get(address(server))).to have_attributes(code: 200, body: '{}')
    ensure
      thread&.join(1)
      server&.close
    end

    it 'refuses a header block over the limit while reading it, not at the deadline' do
      server, thread = serve do |client|
        client.write("HTTP/1.1 200 OK\r\n")
        100.times { |i| client.write("X-Line-#{i}: #{'x' * 40}\r\n") }
        sleep 3 # never finishes the headers
      end
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      expect { described_class.new(max_header_bytes: 1000, deadline: 5).get(address(server)) }
        .to raise_error(described_class::TooLarge, /headers larger than 1000 bytes/)
      expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 2
    ensure
      thread&.kill
      server&.close
    end

    it 'refuses a single endless header line before buffering all of it' do
      server, thread = serve do |client|
        client.write("HTTP/1.1 200 OK\r\nX-Endless: ")
        20.times { client.write('x' * 10_000) }
        sleep 3
      end
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      expect { described_class.new(max_header_bytes: 1000, deadline: 5).get(address(server)) }
        .to raise_error(described_class::TooLarge)
      expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 2
    ensure
      thread&.kill
      server&.close
    end

    it 'keeps counting the final headers after a 103 Early Hints block' do
      server, thread = serve do |client|
        client.write("HTTP/1.1 103 Early Hints\r\nLink: </style.css>; rel=preload\r\n\r\n")
        client.write("HTTP/1.1 200 OK\r\n")
        100.times { |i| client.write("X-Line-#{i}: #{'x' * 40}\r\n") }
        sleep 3
      end

      expect { described_class.new(max_header_bytes: 1000, deadline: 5).get(address(server)) }
        .to raise_error(described_class::TooLarge, /headers larger than 1000 bytes/)
    ensure
      thread&.kill
      server&.close
    end

    it 'counts chunked trailers against the same limit' do
      server, thread = serve do |client|
        client.write("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n2\r\n{}\r\n0\r\n")
        100.times { |i| client.write("X-Trailer-#{i}: #{'x' * 40}\r\n") }
        client.write("\r\n")
      end

      expect { described_class.new(max_header_bytes: 1000).get(address(server)) }
        .to raise_error(described_class::TooLarge)
    ensure
      thread&.join(1)
      server&.close
    end

    it 'reads a chunked body with a few trailers within the limit' do
      server, thread = serve do |client|
        client.write("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n" \
                     "2\r\n{}\r\n0\r\nX-Checksum: abc\r\n\r\n")
      end

      expect(described_class.new(max_header_bytes: 1000).get(address(server)).body).to eq('{}')
    ensure
      thread&.join(1)
      server&.close
    end

    it 'does not count the body against the header limit' do
      server, thread = serve do |client|
        client.write("HTTP/1.1 200 OK\r\nContent-Length: 5000\r\n\r\n#{'x' * 5000}")
      end

      expect(described_class.new(max_header_bytes: 1000).get(address(server)).body.bytesize).to eq(5000)
    ensure
      thread&.join(1)
      server&.close
    end

    it 'hands a real 429 its headers before an oversized body fails' do
      server, thread = serve do |client|
        client.write("HTTP/1.1 429 Too Many Requests\r\nRetry-After: 30\r\n" \
                     "Content-Length: 50\r\n\r\n#{'x' * 50}")
      end
      seen = []

      expect do
        described_class.new(max_bytes: 10).get(address(server)) { |code, h| seen << [code, h['retry-after']] }
      end.to raise_error(described_class::RateLimitedReply) { |error|
        expect([error.retry_after, error.cause]).to match(['30', an_instance_of(described_class::TooLarge)])
      }
      expect(seen).to eq([[429, ['30']]])
    ensure
      thread&.join(1)
      server&.close
    end
  end
end
