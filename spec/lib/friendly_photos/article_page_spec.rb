# frozen_string_literal: true

require 'rails_helper'
require_relative 'news_photo_helpers'

RSpec.describe FriendlyPhotos::ArticlePage do
  include NewsPhotoHelpers

  let(:url) { 'https://www.news.example.com/2019/jane-doe' }

  it 'reads the share tags' do
    page = described_class.parse(url, article_html(alt: 'Jane Doe at her graduation', description: 'Family mourns'))

    expect(page.image_url).to eq('https://news.example.com/img/jane-doe.jpg')
    expect(page.image_alt).to eq('Jane Doe at her graduation')
    expect(page.title).to eq('Jane Doe killed by police in Albany')
    expect(page.description).to eq('Family mourns')
    expect(page.owner).to eq('Albany News')
    expect(page.lead_text).to include('graduation')
  end

  it 'makes a relative image address whole' do
    page = described_class.parse(url, article_html(image: '/img/jane.jpg'))

    expect(page.image_url).to eq('https://www.news.example.com/img/jane.jpg')
  end

  it 'falls back to twitter tags, the title element and the web address' do
    html = '<html><head><title> Jane  Doe </title><meta name="twitter:image" content="https://cdn.example.com/j.jpg">' \
           '<meta name="author" content="R. Reporter"><meta property="article:published_time" content="2019-05-05">' \
           '</head><body></body></html>'
    page = described_class.parse(url, html)

    expect(page.image_url).to eq('https://cdn.example.com/j.jpg')
    expect(page.title).to eq('Jane Doe')
    expect(page.owner).to eq('news.example.com')
    expect(page.author).to eq('R. Reporter')
    expect(page.published).to eq('2019-05-05')
  end

  it 'keeps the page text without scripts or styles' do
    html = '<html><body><script>var jane = "Doe";</script><style>p{}</style><p>Jane   Doe was 34.</p></body></html>'
    page = described_class.parse(url, html)

    expect(page.body_text).to eq('Jane Doe was 34.')
  end

  it 'has no image when the page names none, or names a non-web address' do
    expect(described_class.parse(url, article_html(image: nil))).not_to be_image
    expect(described_class.parse(url, article_html(image: 'javascript:alert(1)'))).not_to be_image
  end

  it 'copes with an empty page' do
    page = described_class.parse(url, '')

    expect([page.image_url, page.title, page.body_text]).to eq([nil, nil, ''])
  end

  it 'reads a page with broken bytes' do
    page = described_class.parse(url, article_html(body: "Jane Doe \xFF\xFE".dup.force_encoding('BINARY')))

    expect(page.body_text).to start_with('Jane Doe')
    expect(page.title).to eq('Jane Doe killed by police in Albany')
  end
end
