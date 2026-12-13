# frozen_string_literal: true

require 'rails_helper'
require_relative 'people_report_helpers'
require_relative 'news_photo_helpers'

RSpec.describe FriendlyPhotos::WaybackLookup do
  def lookup_with(answer)
    http = PeopleReportHelpers::RoutedHttp.new { |_url, _params| answer }
    [described_class.new(http: http), http]
  end

  it 'returns the raw copy of the closest saved page' do
    snapshot = { 'archived_snapshots' => { 'closest' => {
      'available' => true, 'status' => '200',
      'url' => 'http://web.archive.org/web/20190601000000/https://news.example.com/jane'
    } } }
    lookup, http = lookup_with(snapshot)

    expect(lookup.call('https://news.example.com/jane'))
      .to eq('https://web.archive.org/web/20190601000000id_/https://news.example.com/jane')
    expect(http.calls).to eq([['https://archive.org/wayback/available', { url: 'https://news.example.com/jane' }]])
  end

  it 'returns nil when there is no copy' do
    expect(lookup_with('archived_snapshots' => {}).first.call('https://x.example')).to be_nil
  end

  it 'returns nil for a copy that was itself an error page' do
    snapshot = { 'archived_snapshots' => { 'closest' => {
      'available' => true, 'status' => '404', 'url' => 'http://web.archive.org/web/2019/https://x.example'
    } } }
    expect(lookup_with(snapshot).first.call('https://x.example')).to be_nil
  end

  it 'returns nil for an address outside the archive' do
    snapshot = { 'archived_snapshots' => { 'closest' => {
      'available' => true, 'status' => '200', 'url' => 'https://evil.example/web/2019/https://x.example'
    } } }
    expect(lookup_with(snapshot).first.call('https://x.example')).to be_nil
  end

  it 'returns nil when the archive cannot be reached' do
    http = PeopleReportHelpers::RoutedHttp.new { |_url, _params| raise FriendlyPhotos::RequestError, 'http_503' }

    expect(described_class.new(http: http).call('https://x.example')).to be_nil
  end
end
