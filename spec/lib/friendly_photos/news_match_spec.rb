# frozen_string_literal: true

require 'rails_helper'
require_relative 'news_photo_helpers'

RSpec.describe FriendlyPhotos::NewsMatch do
  include NewsPhotoHelpers

  subject(:match) { described_class.new(news_person([])) }

  def page(**html)
    FriendlyPhotos::ArticlePage.parse('https://news.example.com/story', article_html(**html))
  end

  it 'is sure when the name is in the headline' do
    grade = match.grade(page)

    expect([grade.level, grade.reason]).to eq(['high', 'name in headline, summary or caption'])
    expect([grade.booking, grade.scene]).to eq([false, false])
  end

  it 'is sure when the name is only in the image caption' do
    grade = match.grade(page(title: 'Albany protest', alt: 'Jane A. Doe, 34'))

    expect(grade.level).to eq('high')
  end

  it 'is unsure when the name is only in the story text' do
    grade = match.grade(page(title: 'Albany protest grows', body: 'Marchers remembered Jane Doe.'))

    expect([grade.level, grade.reason]).to eq(['medium', 'name only in page text'])
  end

  it 'finds nothing when the name is not on the page' do
    expect(match.grade(page(title: 'City council meets'))).to be_nil
  end

  it 'finds nothing when the first and last names are far apart' do
    expect(match.grade(page(title: 'Jane Smith and Bob Lee speak to Doe family'))).to be_nil
  end

  it 'skips pages with no image, or a logo or placeholder for one' do
    expect(match.grade(page(image: nil))).to be_nil
    expect(match.grade(page(image: 'https://news.example.com/assets/site-logo.png'))).to be_nil
    expect(match.grade(page(image: 'https://news.example.com/img/default-share.jpg'))).to be_nil
    expect(match.grade(page(image: 'https://news.example.com/img/jane.svg'))).to be_nil
  end

  it 'flags a booking photo' do
    expect(match.grade(page(alt: 'Booking photo of Jane Doe')).booking).to be(true)
    expect(match.grade(page(image: 'https://news.example.com/img/jane-doe-mugshot.jpg')).booking).to be(true)
  end

  it 'flags a crime scene or injury picture for a reviewer' do
    expect(match.grade(page(alt: 'Crime scene tape on Main Street')).scene).to be(true)
    expect(match.grade(page(image: 'https://news.example.com/img/jane-doe-autopsy.jpg')).scene).to be(true)
  end
end
