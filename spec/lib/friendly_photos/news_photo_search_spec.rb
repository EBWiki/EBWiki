# frozen_string_literal: true

require 'rails_helper'
require_relative 'news_photo_helpers'

RSpec.describe FriendlyPhotos::NewsPhotoSearch do
  include NewsPhotoHelpers

  def search(pages, wayback: no_archive, **options)
    fetcher = NewsPhotoHelpers::FakeFetcher.new(pages)
    [described_class.new(fetcher: fetcher, wayback: wayback, **options), fetcher]
  end

  it 'returns the photo from a page that names the person' do
    finder, = search({ 'https://a.example/1' => article_html })
    result = finder.call(news_person(['https://a.example/1']))

    expect([result.tried, result.reached]).to eq([1, 1])
    finding = result.findings.first
    expect([finding.image_url, finding.article_url, finding.archive_url, finding.grade.level])
      .to eq(['https://news.example.com/img/jane-doe.jpg', 'https://a.example/1', nil, 'high'])
  end

  it 'stops at the first sure, clean photo' do
    finder, fetcher = search({ 'https://a.example/1' => article_html, 'https://b.example/2' => article_html })
    finder.call(news_person(['https://a.example/1', 'https://b.example/2']))

    expect(fetcher.calls).to eq(['https://a.example/1'])
  end

  it 'keeps looking past a booking photo' do
    finder, fetcher = search({ 'https://a.example/1' => article_html(alt: 'Jane Doe mugshot'),
                               'https://b.example/2' => article_html })
    result = finder.call(news_person(['https://a.example/1', 'https://b.example/2']))

    expect(fetcher.calls.size).to eq(2)
    expect(result.findings.map { |finding| finding.grade.booking }).to eq([true, false])
  end

  it 'reads the archived copy of a page that is gone' do
    snapshot = 'https://web.archive.org/web/2019id_/https://a.example/1'
    finder, = search({ snapshot => article_html(site: nil) },
                     wayback: ->(url) { url == 'https://a.example/1' ? snapshot : nil })
    finding = finder.call(news_person(['https://a.example/1'])).findings.first

    expect(finding.archive_url).to eq(snapshot)
    expect(finding.page.owner).to eq('a.example')
  end

  it 'does not use the archive for a page that refuses the request' do
    asked = []
    finder, = search({ 'https://a.example/1' => 'http_403' }, wayback: ->(url) { asked << url })
    result = finder.call(news_person(['https://a.example/1']))

    expect([result.reached, asked]).to eq([0, []])
  end

  it 'skips social media, file links and broken addresses, and reads at most max_links pages' do
    urls = ['https://www.facebook.com/jane', 'https://youtu.be/abc', 'https://a.example/report.pdf', 'http://bad host/x',
            'https://a.example/1', 'https://a.example/2', 'https://a.example/3']
    finder, fetcher = search({}, max_links: 2)
    result = finder.call(news_person(urls))

    expect(fetcher.calls).to eq(['https://a.example/1', 'https://a.example/2'])
    expect([result.tried, result.reached, result.findings]).to eq([2, 0, []])
  end

  it 'counts why pages could not be read' do
    finder, = search({ 'https://a.example/1' => 'http_403', 'https://a.example/2' => 'http_404' })
    result = finder.call(news_person(['https://a.example/1', 'https://a.example/2']))

    expect(result.failures).to eq('http_403' => 1, 'http_404' => 1, 'no_archive_copy' => 1)
  end

  it 'counts an archived copy that also fails' do
    snapshot = 'https://web.archive.org/web/2019id_/https://a.example/1'
    finder, = search({ snapshot => 'http_503' }, wayback: ->(_url) { snapshot })
    result = finder.call(news_person(['https://a.example/1']))

    expect(result.failures).to eq('http_404' => 1, 'archive_http_503' => 1)
  end

  it 'counts an unexpected error on one page and goes on to the next' do
    broken = Object.new
    def broken.get(url)
      raise NoMethodError, 'boom' if url.end_with?('/1')

      NewsPhotoHelpers::FakeFetcher::Page.new(url, NewsPhotoHelpers.instance_method(:article_html).bind_call(self))
    end
    result = described_class.new(fetcher: broken, wayback: no_archive)
                            .call(news_person(['https://a.example/1', 'https://a.example/2']))

    expect(result.failures).to eq('unexpected_NoMethodError' => 1)
    expect(result.findings.size).to eq(1)
  end

  it 'counts why pages that were read gave no photo' do
    finder, = search({ 'https://a.example/1' => article_html(image: nil),
                       'https://a.example/2' => article_html(title: 'Council meets', alt: nil) })
    result = finder.call(news_person(['https://a.example/1', 'https://a.example/2']))

    expect(result.misses).to eq('no_image' => 1, 'name_not_in_headline' => 1)
  end

  describe 'with a sizer' do
    def sizer(sizes)
      asked = []
      probe = lambda do |url|
        asked << url
        sizes[url]
      end
      [probe, asked]
    end

    it 'skips a banner-shaped image and keeps looking' do
      banner = 'https://news.example.com/img/banner.jpg'
      probe, = sizer(banner => FriendlyPhotos::ImageSize.new(600, 180),
                     'https://news.example.com/img/jane-doe.jpg' => FriendlyPhotos::ImageSize.new(400, 500))
      finder, = search({ 'https://a.example/1' => article_html(image: banner), 'https://b.example/2' => article_html },
                       sizer: probe)
      result = finder.call(news_person(['https://a.example/1', 'https://b.example/2']))

      expect(result.findings.map(&:image_url)).to eq(['https://news.example.com/img/jane-doe.jpg'])
      expect(result.misses).to eq('logo_or_banner_shape' => 1)
    end

    it 'keeps the size of the photo it picked, for the report' do
      probe, = sizer('https://news.example.com/img/jane-doe.jpg' => FriendlyPhotos::ImageSize.new(400, 500))
      finder, = search({ 'https://a.example/1' => article_html }, sizer: probe)
      result = finder.call(news_person(['https://a.example/1']))

      expect(result.findings.map { |finding| finding.image_size.to_s }).to eq(['400x500'])
    end

    it 'asks the size only of images that pass every other check' do
      probe, asked = sizer({})
      finder, = search({ 'https://a.example/1' => article_html(image: 'https://news.example.com/site-logo.png'),
                         'https://b.example/2' => article_html(title: 'Weather', alt: 'Clouds'),
                         'https://c.example/3' => article_html },
                       sizer: probe)
      finder.call(news_person(['https://a.example/1', 'https://b.example/2', 'https://c.example/3']))

      expect(asked).to eq(['https://news.example.com/img/jane-doe.jpg'])
    end
  end
end
