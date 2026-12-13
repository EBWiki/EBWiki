# frozen_string_literal: true

require 'rails_helper'
require 'news_suggestions'

# Unit: framing checks on header hashes shaped like Net::HTTP#to_hash.
RSpec.describe NewsSuggestions::Gdelt::Framing do
  def check(headers)
    described_class.check!(headers)
  end

  it 'accepts a reply with no framing headers' do
    expect { check({}) }.not_to raise_error
  end

  it 'accepts exactly one chunked coding, ignoring case and spaces' do
    expect { check('transfer-encoding' => [' Chunked ']) }.not_to raise_error
  end

  [[''], ['', 'chunked'], ['chunked', ''], ['chunked, '], [',chunked'], %w[chunked chunked],
   ['gzip, chunked'], ['identity']].each do |value|
    it "refuses Transfer-Encoding #{value.inspect}" do
      expect { check('transfer-encoding' => value) }
        .to raise_error(Net::HTTPBadResponse, 'unsupported Transfer-Encoding')
    end
  end

  it 'refuses Content-Length together with Transfer-Encoding' do
    expect { check('transfer-encoding' => ['chunked'], 'content-length' => ['2']) }
      .to raise_error(Net::HTTPBadResponse, 'invalid Content-Length')
  end

  it 'refuses a Content-Length that is not a plain number' do
    expect { check('content-length' => ['2junk']) }.to raise_error(Net::HTTPBadResponse, 'invalid Content-Length')
  end

  it 'refuses a reply with Content-Range, since no range was asked for' do
    expect { check('content-range' => ['bytes 0-1/10']) }
      .to raise_error(Net::HTTPBadResponse, 'unexpected Content-Range')
  end

  it 'refuses a compressed reply' do
    expect { check('content-encoding' => ['gzip']) }.to raise_error(Net::HTTPBadResponse, 'unexpected Content-Encoding')
  end
end
