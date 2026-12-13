# frozen_string_literal: true

require 'rails_helper'
require 'news_suggestions'
require 'stringio'

# Unit: the strict chunk reader over an in-memory socket.
RSpec.describe NewsSuggestions::Gdelt::StrictChunks do
  let(:reader_class) do
    Class.new do
      include NewsSuggestions::Gdelt::StrictChunks

      def initialize(socket)
        @socket = socket
      end

      def decode
        body = +''
        read_chunked(body, @socket)
        body
      end
    end
  end

  def decode(wire)
    reader_class.new(Net::BufferedIO.new(StringIO.new(wire))).decode
  end

  it 'decodes well-formed chunks, extensions and trailers' do
    expect(decode("2\r\n{}\r\n1;name=value\r\n \r\n0\r\nX-Trailer: y\r\n\r\n")).to eq('{} ')
  end

  {
    'junk after the size' => "2xyz\r\n{}\r\n0\r\n\r\n",
    'a size line ended by a bare LF' => "2\n{}\r\n0\r\n\r\n",
    'no size digits' => ";x\r\n{}\r\n0\r\n\r\n",
    'a missing delimiter after a chunk' => "2\r\n{}XX0\r\n\r\n",
    'too many size digits' => "#{'0' * 17}2\r\n{}\r\n0\r\n\r\n"
  }.each do |problem, wire|
    it "refuses #{problem}" do
      expect { decode(wire) }.to raise_error(Net::HTTPBadResponse)
    end
  end
end
