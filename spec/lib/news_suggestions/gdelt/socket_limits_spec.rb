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

    expect(seen.to_h).to eq(status: 429, retry_after: '30')
  end

  it 'starts over at each status line, so a 103 block does not leak into the final reply' do
    io = socket("HTTP/1.1 103 Early Hints\r\nRetry-After: 99\r\n\r\nHTTP/1.1 429 Too Many Requests\r\n")
    4.times { io.readline }

    expect(seen.to_h).to eq(status: 429, retry_after: nil)
  end

  it 'ignores a Retry-After after the headers end, such as a chunked trailer' do
    io = socket("HTTP/1.1 429 Too Many Requests\r\n\r\n0\r\nRetry-After: 99\r\n")
    4.times { io.readline }

    expect(seen.to_h).to eq(status: 429, retry_after: nil)
  end

  it 'gives the status with a limit error' do
    io = socket("HTTP/1.1 429 Too Many Requests\r\nX-Padding: #{'x' * 2000}\r\n")
    io.readline

    expect { io.readline }.to raise_error(NewsSuggestions::Gdelt::HttpClient::TooLarge) do |error|
      expect(error.status).to eq(429)
    end
  end
end
