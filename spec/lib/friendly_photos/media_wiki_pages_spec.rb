# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FriendlyPhotos::MediaWikiPages do
  def error_reply(code)
    { 'error' => { 'code' => code, 'info' => 'Search for Jane Doe failed.' } }
  end

  it 'returns the pages of a normal reply' do
    data = { 'query' => { 'pages' => { '1' => { 'title' => 'A' }, '2' => { 'title' => 'B' } } } }

    expect(described_class.from(data).map { |page| page['title'] }).to eq(%w[A B])
  end

  it 'returns no pages when the search matched nothing' do
    expect(described_class.from({ 'batchcomplete' => '' })).to eq([])
  end

  it 'raises a request error named after the MediaWiki error code' do
    expect { described_class.from(error_reply('cirrussearch-query-too-long')) }
      .to raise_error(FriendlyPhotos::RequestError, 'mediawiki_cirrussearch-query-too-long')
  end

  it 'uses a fixed name when the error code is not a plain identifier' do
    expect { described_class.from(error_reply('Jane Doe <script>')) }
      .to raise_error(FriendlyPhotos::RequestError, 'mediawiki_error')
    expect { described_class.from({ 'error' => 'unavailable' }) }
      .to raise_error(FriendlyPhotos::RequestError, 'mediawiki_error')
  end

  [
    { 'detail' => 'unavailable' },
    { 'query' => { 'pages' => 'unavailable' } },
    { 'query' => { 'pages' => nil } },
    { 'query' => { 'pages' => { '42' => nil } } }
  ].each do |reply|
    it "raises for the unreadable reply #{reply.inspect}" do
      expect { described_class.from(reply) }
        .to raise_error(FriendlyPhotos::RequestError, 'mediawiki_unexpected_reply')
    end
  end
end
