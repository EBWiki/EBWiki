# frozen_string_literal: true

require 'rails_helper'
require 'news_suggestions'
require 'stringio'

# Unit: the strict chunk reader over an in-memory socket.
RSpec.describe NewsSuggestions::Gdelt::StrictChunks do
  let(:limits) { NewsSuggestions::Gdelt::SocketLimits }
  let(:reader_class) do
    base = Class.new do
      def initialize(socket)
        @socket = socket
      end

      def decode
        body = +''
        read_chunked(body, @socket)
        body
      end

      private

      # Stands in for Net::HTTP's own reader.
      def read_chunked(_dest, _chunk_data_io)
        raise 'lenient reader used'
      end
    end
    Class.new(base) { prepend NewsSuggestions::Gdelt::StrictChunks }
  end

  def limited(wire)
    settings = limits::Settings.new(header_bytes: 10_000, stop_at: Float::INFINITY, clock: -> { 0.0 },
                                    seen: limits::ReplySeen.new)
    limits.install(Net::BufferedIO.new(StringIO.new(wire)), settings)
  end

  def decode(wire)
    reader_class.new(limited(wire)).decode
  end

  it 'is used for every Net::HTTPResponse' do
    expect(Net::HTTPResponse.ancestors).to include(described_class)
  end

  it 'leaves replies read without SocketLimits to Net::HTTP' do
    socket = Net::BufferedIO.new(StringIO.new("2\r\n{}\r\n0\r\n\r\n"))

    expect { reader_class.new(socket).decode }.to raise_error('lenient reader used')
  end

  it 'decodes well-formed chunks, extensions and trailers' do
    expect(decode("2\r\n{}\r\n1;name=value\r\n \r\n0\r\nX-Trailer: y\r\n\r\n")).to eq('{} ')
  end

  it 'accepts a trailer value with a tab and non-ASCII bytes' do
    expect(decode("2\r\n{}\r\n0\r\nX-T: a\tb\xC3\xA9\r\n\r\n".b)).to eq('{}')
  end

  it 'accepts a chunk size padded with leading zeros' do
    expect(decode("#{'0' * 20}2\r\n{}\r\n0000\r\n\r\n")).to eq('{}')
  end

  it 'accepts tabs, escaped visible characters and non-ASCII bytes in a quoted value' do
    expect(decode("2;a=\"x\ty\\\tz\\q\xC3\xA9\"\r\n{}\r\n0\r\n\r\n".b)).to eq('{}')
  end

  it 'accepts several extensions, spaces around them and quoted values' do
    expect(decode("2 ; a ; b = \"x \\\" y\"\r\n{}\r\n0\r\n\r\n")).to eq('{}')
  end

  {
    'junk after the size' => "2xyz\r\n{}\r\n0\r\n\r\n",
    'a size line ended by a bare LF' => "2\n{}\r\n0\r\n\r\n",
    'no size digits' => ";x\r\n{}\r\n0\r\n\r\n",
    'a missing delimiter after a chunk' => "2\r\n{}XX0\r\n\r\n",
    'more than 16 significant size digits' => "1#{'0' * 16}\r\n{}\r\n0\r\n\r\n",
    'a NUL in a quoted extension value' => "2;a=\"x\u0000y\"\r\n{}\r\n0\r\n\r\n",
    'a NUL after a backslash in a quoted extension value' => "2;a=\"x\\\u0000\"\r\n{}\r\n0\r\n\r\n",
    'a DEL in a quoted extension value' => "2;a=\"x\u007Fy\"\r\n{}\r\n0\r\n\r\n",
    'an empty extension' => "2;\r\n{}\r\n0\r\n\r\n",
    'an extension with an empty value' => "2;a=\r\n{}\r\n0\r\n\r\n",
    'an extension with an unclosed quote' => "2;a=\"x\r\n{}\r\n0\r\n\r\n",
    'an extension name with a space in it' => "2;a b\r\n{}\r\n0\r\n\r\n",
    'a trailer ended by a bare LF' => "2\r\n{}\r\n0\r\nX-T: y\n\r\n",
    'a final empty line that is a bare LF' => "2\r\n{}\r\n0\r\n\n",
    'a trailer that is not a header field' => "2\r\n{}\r\n0\r\njunk\r\n\r\n",
    'a NUL in a trailer value' => "2\r\n{}\r\n0\r\nX-T: a\u0000b\r\n\r\n",
    'a DEL in a trailer value' => "2\r\n{}\r\n0\r\nX-T: a\u007Fb\r\n\r\n"
  }.each do |problem, wire|
    it "refuses #{problem}" do
      expect { decode(wire) }.to raise_error(Net::HTTPBadResponse)
    end
  end
end
