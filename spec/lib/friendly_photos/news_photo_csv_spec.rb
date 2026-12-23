# frozen_string_literal: true

require 'rails_helper'
require 'csv'
require_relative 'news_photo_helpers'

RSpec.describe FriendlyPhotos::NewsPhotoCsv do
  include NewsPhotoHelpers

  def csv_for(rows)
    CSV.parse(described_class.new(base_urls: { 'staging' => 'https://staging.ebwiki.org/' }).generate(rows),
              headers: true)
  end

  def row_with(url, html, size: nil)
    page = FriendlyPhotos::ArticlePage.parse(url, html)
    grade = FriendlyPhotos::NewsMatch.new(news_person([])).grade(page)
    finding = FriendlyPhotos::NewsPhotoSearch::Finding.new(page: page, article_url: url, archive_url: nil,
                                                           grade: grade, order: 0, image_size: size)
    FriendlyPhotos::NewsPhotoReport::Row.new(person: news_person([url]), status: 'found', finding: finding,
                                             alternates: [], tried: 1, reached: 1)
  end

  it 'writes the photo, its page, its owner and what using it takes' do
    line = csv_for([row_with('https://a.example/1', article_html)]).first

    expect(line['person_name']).to eq('Jane Doe')
    expect(line['case_urls']).to eq('https://staging.ebwiki.org/cases/jane-doe')
    expect(line['image_url']).to eq('https://news.example.com/img/jane-doe.jpg')
    expect(line['article_url']).to eq('https://a.example/1')
    expect(line['owner']).to eq('Albany News')
    expect(line['flagged_booking_photo']).to eq('no')
    expect(line['rights']).to eq('copyrighted; owner: Albany News; needs permission or a fair-use call')
    expect(line.headers).to eq(described_class::HEADERS)
  end

  it 'gives the photo size and whether it fills the 250x250 case photo' do
    big = FriendlyPhotos::ImageSize.new(600, 400)
    small = FriendlyPhotos::ImageSize.new(200, 240)
    lines = csv_for([row_with('https://a.example/1', article_html, size: big),
                     row_with('https://a.example/2', article_html, size: small),
                     row_with('https://a.example/3', article_html)])

    expect(lines.map { |line| [line['image_size'], line['fits_case_photo']] })
      .to eq([%w[600x400 yes], %w[200x240 no], ['', 'unknown']])
  end

  it 'points to the file page for a Wikipedia image' do
    line = csv_for([row_with('https://en.wikipedia.org/wiki/Jane_Doe', article_html)]).first

    expect(line['rights']).to eq('Wikipedia page image: check the license on its file page')
  end

  it 'leaves the photo columns empty when nothing was found' do
    row = FriendlyPhotos::NewsPhotoReport::Row.new(person: news_person([]), status: 'no_links', alternates: [],
                                                   tried: 0, reached: 0)
    line = csv_for([row]).first

    expect([line['status'], line['image_url'].to_s, line['links_tried']]).to eq(['no_links', '', '0'])
  end

  it 'keeps a cell from being read as a formula' do
    line = csv_for([row_with('https://a.example/1', article_html(site: '=cmd()'))]).first

    expect(line['owner']).to start_with("'=")
  end
end
