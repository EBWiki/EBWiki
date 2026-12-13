# frozen_string_literal: true

require 'rails_helper'
require 'csv'
require 'tmpdir'
require_relative 'news_photo_helpers'
require_relative 'people_report_helpers'
require_relative 'image_bytes_helpers'
require_relative '../../../lib/friendly_photos/news_photo_cli'

# End to end: an export in, a CSV and a summary out. The web is a table of
# pages, and the archive knows one copy of a page that is gone.
RSpec.describe FriendlyPhotos::NewsPhotoCli do
  include NewsPhotoHelpers
  include ImageBytesHelpers

  let(:snapshot) { 'https://web.archive.org/web/2019id_/https://gone.example/john' }
  let(:fetcher) do
    NewsPhotoHelpers::FakeFetcher.new(
      'https://a.example/jane' => article_html,
      snapshot => article_html(title: 'John Roe remembered', image: 'https://gone.example/john.jpg', site: nil,
                               alt: 'John Roe'),
      'https://k.example/kim' => article_html(title: 'Kim Lee', alt: 'Kim Lee', image: 'https://k.example/strip.png')
    )
  end
  # Sizes are read from each image's first bytes; the strip is a banner.
  let(:image_fetcher) do
    ImageBytesHelpers::FakeImageFetcher.new('https://news.example.com/img/jane-doe.jpg' => jpeg_bytes(400, 500),
                                            'https://gone.example/john.jpg' => png_bytes(500, 500),
                                            'https://k.example/strip.png' => png_bytes(728, 90))
  end
  let(:http) do
    PeopleReportHelpers::RoutedHttp.new do |_url, params|
      next {} unless params[:url] == 'https://gone.example/john'

      { 'archived_snapshots' => { 'closest' => {
        'available' => true, 'status' => '200', 'url' => 'http://web.archive.org/web/2019/https://gone.example/john'
      } } }
    end
  end

  def record(case_id, name, urls, avatar: nil)
    FriendlyPhotos::CaseRecord.new(source: 'staging', case_id: case_id, slug: name.downcase.tr(' ', '-'), title: name,
                                   state_name: 'New York', date: '2019-05-04', subject_names: [name],
                                   avatar: avatar, source_urls: urls)
  end

  def export(dir, records)
    path = File.join(dir, 'staging.log')
    lines = records.map { |item| FriendlyPhotos::CaseExport.line(item) }
    File.write(path, "#{lines.join("\n")}\n#{FriendlyPhotos::CaseExport.done_line(records.size)}\n",
               encoding: Encoding::UTF_8)
    path
  end

  it 'writes the CSV and the summary' do
    Dir.mktmpdir do |dir|
      path = export(dir, [record(1, 'Jane Doe', ['https://a.example/jane']),
                          record(2, 'John Roe', ['https://gone.example/john']),
                          record(3, 'Amy Poe', [], avatar: 'amy.jpg'),
                          record(4, 'Al Bee', []),
                          record(5, 'Kim Lee', ['https://k.example/kim'])])
      out = StringIO.new
      code = described_class.call(['--export', "staging=#{path}", '--base-url', 'staging=https://staging.ebwiki.org',
                                   '--out', File.join(dir, 'n.csv'), '--summary', File.join(dir, 'n.json'),
                                   '--workers', '2'],
                                  out: out, err: StringIO.new, fetcher: fetcher, http: http,
                                  image_fetcher: image_fetcher)

      expect(code).to eq(0)
      rows = CSV.read(File.join(dir, 'n.csv'), headers: true).to_h { |row| [row['person_name'], row] }
      expect(rows.transform_values { |row| row['status'] })
        .to eq('Al Bee' => 'no_links', 'Amy Poe' => 'has_image', 'Jane Doe' => 'found', 'John Roe' => 'found',
               'Kim Lee' => 'not_found')
      expect(rows['John Roe']['archive_url']).to eq(snapshot)
      expect(rows['John Roe']['owner']).to eq('gone.example')
      summary = JSON.parse(File.read(File.join(dir, 'n.json')))
      expect(summary).to include('found' => 2, 'has_image' => 1, 'no_links' => 1, 'not_found' => 1, 'people' => 5,
                                 'page_failure_reasons' => { 'http_404' => 1 },
                                 'page_miss_reasons' => { 'logo_or_banner_shape' => 1 })
      expect(JSON.parse(out.string)).to eq(summary.except('page_failure_reasons', 'page_miss_reasons'))
    end
  end

  it 'explains a missing export' do
    err = StringIO.new

    expect(described_class.call([], out: StringIO.new, err: err, fetcher: fetcher, http: http,
                                image_fetcher: image_fetcher)).to eq(2)
    expect(err.string).to include('give at least one --export')
  end
end
