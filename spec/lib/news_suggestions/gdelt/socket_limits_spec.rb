# frozen_string_literal: true

require 'rails_helper'
require 'news_suggestions'
require 'stringio'

# Unit: the limits on a Net::BufferedIO over an in-memory stream, with a
# simulated clock, so no socket and no real time are involved.
RSpec.describe NewsSuggestions::Gdelt::SocketLimits do
  let(:now) { [0.0] }
  let(:seen) { described_class::ReplySeen.new }

  def socket(text, stop_at: 30.0, header_bytes: 1000)
    io = Net::BufferedIO.new(StringIO.new(text))
    settings = described_class::Settings.new(header_bytes: header_bytes, stop_at: stop_at,
                                             clock: -> { now.first }, seen: seen)
    described_class.install(io, settings)
  end

  it 'stops at once when the deadline has passed, even with input ready' do
    io = socket("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\n{}")
    now[0] = 30.0

    expect { io.readline }.to raise_error(NewsSuggestions::Gdelt::HttpClient::DeadlineExceeded)
  end

  it 'reads normally before the deadline' do
    io = socket("HTTP/1.1 200 OK\r\n\r\n")

    expect(io.readline).to eq('HTTP/1.1 200 OK')
  end

  it 'records the status and the Retry-After of the reply being read' do
    io = socket("HTTP/1.1 429 Too Many Requests\r\nRetry-After: 30\r\nX-Other: y\r\n")
    3.times { io.readline }

    expect(seen.to_h).to eq(status: 429, retry_after: '30', retry_after_at: 0.0)
  end

  it 'starts over at each status line, so a 103 block does not leak into the final reply' do
    io = socket("HTTP/1.1 103 Early Hints\r\nRetry-After: 99\r\n\r\nHTTP/1.1 429 Too Many Requests\r\n")
    4.times { io.readline }

    expect(seen.to_h).to eq(status: 429, retry_after: nil, retry_after_at: nil)
  end

  it 'ignores a Retry-After after the headers end, such as a chunked trailer' do
    io = socket("HTTP/1.1 429 Too Many Requests\r\n\r\n0\r\nRetry-After: 99\r\n")
    4.times { io.readline }

    expect(seen.to_h).to eq(status: 429, retry_after: nil, retry_after_at: nil)
  end

  it 'gives the status with a limit error' do
    io = socket("HTTP/1.1 429 Too Many Requests\r\nX-Padding: #{'x' * 2000}\r\n")
    io.readline

    expect { io.readline }.to raise_error(NewsSuggestions::Gdelt::HttpClient::TooLarge) do |error|
      expect(error.status).to eq(429)
    end
  end

  it 'recognizes the status line shapes net-http accepts' do
    ['HTTP 429 Slow', "HTTP/1.1  429 Slow", "http/1.0\t429"].each do |status_line|
      seen.status = nil
      socket("#{status_line}\r\n").readline

      expect(seen.status).to eq(429), status_line
    end
  end

  it 'stops a line read from the buffer once the deadline passes' do
    io = socket("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\n{}")
    io.readline
    now[0] = 30.0

    expect { io.readline }.to raise_error(NewsSuggestions::Gdelt::HttpClient::DeadlineExceeded)
  end

  it 'stops a body read from the buffer once the deadline passes' do
    io = socket("HTTP/1.1 200 OK\r\n\r\n{}")
    2.times { io.readline }
    now[0] = 30.0

    expect { io.read(2) }.to raise_error(NewsSuggestions::Gdelt::HttpClient::DeadlineExceeded)
  end

  it 'reads buffered body bytes before the deadline' do
    io = socket("HTTP/1.1 200 OK\r\n\r\n{}")
    2.times { io.readline }

    expect(io.read(2)).to eq('{}')
  end

  it 'records no status from a line net-http would refuse' do
    ['HTTP/1.1 4290 Slow', 'HTTP/1.1 429x', 'HTTP/1.1 42'].each do |status_line|
      seen.status = nil
      socket("#{status_line}\r\n").readline

      expect(seen.status).to be_nil, status_line
    end
  end

  it 'records when the Retry-After arrived' do
    io = socket("HTTP/1.1 429 Too Many Requests\r\nX-Other: y\r\nRetry-After: 30\r\n")
    io.readline
    now[0] = 4.0
    2.times { io.readline }

    expect(seen.retry_after_at).to eq(4.0)
  end

  it 'keeps the final status when a chunked trailer looks like a status line' do
    io = socket("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n0\r\nHTTP/1.1 429 Slow\r\n\r\n")
    6.times { io.readline }

    expect(seen.to_h).to eq(status: 200, retry_after: nil, retry_after_at: nil)
  end

  it 'reads only the first line of a reply as its status line, and refuses a second one as a header' do
    io = socket("HTTP/1.1 200 OK\r\nHTTP/1.1 429 Slow\r\n\r\n")
    io.readline

    expect { io.readline }.to raise_error(Net::HTTPBadResponse)
    expect(seen.status).to eq(200)
  end

  it 'keeps a Retry-After folded onto continuation lines, joined as net-http joins it' do
    { "Retry-After:\r\n 30\r\n" => '30', "Retry-After: 3\r\n\t0\r\n" => '3 0' }.each do |field, value|
      seen.retry_after = nil
      io = socket("HTTP/1.1 429 Too Many Requests\r\n#{field}")
      3.times { io.readline }

      expect(seen.retry_after).to eq(value)
    end
  end

  it 'does not fold a continuation line into Retry-After after another header' do
    io = socket("HTTP/1.1 429 Too Many Requests\r\nRetry-After: 30\r\nX-Other: a\r\n b\r\n")
    4.times { io.readline }

    expect(seen.retry_after).to eq('30')
  end

  it 'refuses a line cut off by the connection closing, without recording it' do
    io = socket("HTTP/1.1 429 Too Many Requests\r\nRetry-After: 30\r\nRetry-After: 3")
    2.times { io.readline }

    expect { io.readuntil("\n", true) }.to raise_error(EOFError)
    expect(seen.retry_after).to eq('30')
  end

  it 'refuses a cut-off header line even when net-http asks to ignore EOF' do
    io = socket("HTTP/1.1 429 Too Many Requests\r\nRetry-After: 3")
    io.readline

    expect { io.readuntil("\n", true) }.to raise_error(EOFError)
    expect(seen.retry_after).to be_nil
  end

  {
    'a bare CR inside a value' => "X-A: a\rb\r\n",
    'a NUL in a value' => "X-A: a\u0000b\r\n",
    'a DEL in a value' => "X-A: a\u007Fb\r\n",
    'a space inside the name' => "Bad Name: x\r\n",
    'no colon' => "NoColon\r\n",
    'an empty name' => ": x\r\n",
    'a continuation before any field' => " 30\r\n",
    'a line of only spaces' => "   \r\n"
  }.each do |problem, line|
    it "refuses a header line with #{problem}" do
      io = socket("HTTP/1.1 429 Too Many Requests\r\n#{line}")
      io.readline

      expect { io.readline }.to raise_error(Net::HTTPBadResponse)
      expect(seen.status).to eq(429)
    end
  end

  it 'accepts tabs, non-ASCII bytes, space before the colon and folded values' do
    io = socket("HTTP/1.1 429 Too Many Requests\r\nX-A: a\tb\xC3\xA9\r\nX-B : c\r\n d\r\nRetry-After: 30\n\r\n".b)
    5.times { io.readline }

    expect(seen.to_h).to eq(status: 429, retry_after: '30', retry_after_at: 0.0)
  end

  it 'refuses an unfinished line as soon as it passes the budget left, before the read times out' do
    io = socket("HTTP/1.1 200 OK\r\nX-Long: #{'x' * 200}", header_bytes: 100)
    io.readline

    expect { io.readline }.to raise_error(NewsSuggestions::Gdelt::HttpClient::TooLarge)
  end

  it 'counts a complete line only through its newline, not the body buffered after it' do
    io = socket("HTTP/1.1 200 OK\r\n\r\n#{'x' * 1000}", header_bytes: 100)

    expect(2.times.map { io.readline }).to eq(['HTTP/1.1 200 OK', ''])
  end

  it 'records a Retry-After in full even if the caller is cancelled while it is being recorded' do
    target = Thread.current
    fired = false
    clock = lambda do
      if seen.retry_after && !fired
        fired = true
        Thread.new { target.raise(Interrupt) }.join
      end
      0.0
    end
    settings = described_class::Settings.new(header_bytes: 1000, stop_at: 30.0, clock: clock, seen: seen)
    io = described_class.install(
      Net::BufferedIO.new(StringIO.new("HTTP/1.1 429 Too Many Requests\r\nRetry-After: 30\r\n")), settings
    )
    io.readline

    expect { io.readline }.to raise_error(Interrupt)
    expect(seen.to_h).to eq(status: 429, retry_after: '30', retry_after_at: 0.0)
  end
end
