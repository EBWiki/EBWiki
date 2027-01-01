# frozen_string_literal: true

require 'rails_helper'
require_relative 'news_photo_helpers'

RSpec.describe FriendlyPhotos::NewsMatch do
  include NewsPhotoHelpers

  subject(:match) { described_class.new(news_person([], name: 'Jane A. Doe')) }

  def page(**html)
    FriendlyPhotos::ArticlePage.parse('https://news.example.com/story', article_html(**html))
  end

  it 'is sure when the image caption names the person' do
    grade = match.grade(page(title: 'Albany news', alt: 'Jane Doe at her graduation'))

    expect([grade.level, grade.reason]).to eq(['high', 'image caption names the person'])
    expect([grade.booking, grade.scene]).to eq([false, false])
  end

  it 'is sure on a memorial or obituary page about the person' do
    %w[Jane\ Doe,\ age\ 34 Jane\ Doe\ Obituary\ (1985\ -\ 2019) RIP\ Jane\ Doe].each do |title|
      grade = match.grade(page(title: title, alt: nil))

      expect([grade.level, grade.reason]).to eq(['high', 'page is about the person (memorial or obituary)'])
    end
  end

  it 'is sure on a grave or memorial-card page and when the title is only the name' do
    titles = ['Jane A. Doe Jr. (1965-2019) - Find a Grave Memorial', 'Jane Doe - DC Shrines', 'Jane Doe']
    titles.each do |title|
      grade = match.grade(page(title: title, alt: nil, image: 'https://gunmemorial.org/og_image?victimId=1'))

      expect(grade.level).to eq('high'), title
    end
  end

  it 'is unsure of a caption on a protest story or a story picture' do
    [page(title: 'Hundreds rally for Jane Doe', alt: 'A sign for Jane Doe'),
     page(title: 'Albany case', alt: 'Jane Doe', image: 'https://news.example.com/img/police-line.jpg')].each do |story|
      expect(match.grade(story).level).to eq('medium')
    end
  end

  it 'is unsure of a memorial page whose years do not fit the case' do
    grade = match.grade(page(title: 'Jane Doe (1901-1950) - Find a Grave Memorial', alt: nil))

    expect(grade.level).to eq('medium')
    expect(grade.reason).to start_with("memorial page's years don't match")
    expect(match.grade(page(title: 'Jane Doe (1980-2020) - Find a Grave', alt: nil)).level).to eq('high')
  end

  it 'flags a police camera still for a look by eye' do
    still = page(title: 'Watch bodycam footage of Jane Doe', alt: 'Jane Doe',
                 image: 'https://news.example.com/img/screen-shot-2020.png')

    expect(match.grade(still).scene).to be(true)
  end

  it 'treats a short news headline as a headline, not a memorial page' do
    ['Jane Doe shot', 'Jane Doe killed', 'Jane Doe: police video'].each do |title|
      expect(match.grade(page(title: title, alt: nil)).level).to eq('medium'), title
    end
  end

  it 'is unsure when only the headline names the person' do
    grade = match.grade(page(alt: nil))

    expect(grade.level).to eq('medium')
    expect(grade.reason).to eq('headline names the person; check the photo is of them')
  end

  it 'skips a story picture of the scene or the police when only the headline names the person' do
    %w[police-line.jpg 0727_NWS_OIS.034.jpg crash-site.jpg officer-involved-shooting.jpg
       robbery-gun.jpg taserdeath.jpg CHP-file.jpg Stabbing.jpg i95-highway.jpg].each do |file|
      story = page(alt: nil, image: "https://news.example.com/img/#{file}")

      expect(match.grade(story)).to be_nil
      expect(match.miss(story)).to eq('scene_or_police_image')
    end
  end

  it 'skips a page whose headline and caption leave the person out' do
    story = page(title: 'Albany protest grows', alt: nil, body: 'Marchers remembered Jane Doe.')

    expect(match.grade(story)).to be_nil
    expect(match.miss(story)).to eq('name_not_in_headline')
  end

  it 'skips a headline where the first and last names are far apart' do
    expect(match.grade(page(title: 'Jane Smith and Bob Lee speak to Doe family', alt: nil))).to be_nil
  end

  it 'skips pages with no image, or site artwork and stock pictures' do
    expect(match.miss(page(image: nil))).to eq('no_image')
    %w[assets/site-logo.png img/default-share.jpg img/jane.svg 2017/02/thinkstockphotos-513.jpg
       uploads/WDD-Filler-Photo.png MNLA_FilePhotos_0016.jpg No-Photo-Available.jpg
       img/MNLA-Facebook.jpg content/tncms/custom/image/74.jpg?resize=600%2C180
       storage-e/obituary_special_imgs/378/meta_img_10759378.jpg].each do |path|
      expect(match.miss(page(image: "https://news.example.com/#{path}"))).to eq('site_or_stock_image')
    end
  end

  it 'flags a booking photo' do
    expect(match.grade(page(alt: 'Booking photo of Jane Doe')).booking).to be(true)
    expect(match.grade(page(image: 'https://news.example.com/img/jane-doe-mugshot.jpg')).booking).to be(true)
  end

  it 'flags a crime scene or injury picture for a reviewer' do
    expect(match.grade(page(alt: 'Jane Doe; crime scene tape on Main Street')).scene).to be(true)
    expect(match.grade(page(image: 'https://news.example.com/img/jane-doe-autopsy.jpg')).scene).to be(true)
  end

  describe 'with the image size' do
    it 'skips a banner-shaped image, a logo or an ad' do
      expect(match.miss(page, size: size(600, 180))).to eq('logo_or_banner_shape')
      expect(match.grade(page, size: size(600, 180))).to be_nil
      expect(match.grade(page, size: size(400, 500)).level).to eq('high')
    end

    it 'is unsure of a caption on a wide news picture, which is usually the scene' do
      grade = match.grade(page(title: 'Albany news', alt: 'Jane Doe lived here'), size: size(1280, 720))

      expect([grade.level, grade.reason])
        .to eq(['medium', 'caption names the person on a wide picture, usually the scene; check the photo'])
    end

    it 'keeps a wide memorial card sure' do
      grade = match.grade(page(title: 'Jane Doe', alt: nil, image: 'https://gunmemorial.org/og_image?victimId=1'),
                          size: size(1200, 630))

      expect(grade.level).to eq('high')
    end

    it 'grades as before when the size is unknown' do
      expect(match.grade(page(title: 'Albany news', alt: 'Jane Doe lived here'), size: nil).level).to eq('high')
    end
  end

  it 'is unsure of a memorial page whose picture is named like a street scene' do
    image = 'https://blogger.googleusercontent.com/img/b/R29v/w1200-h630-p/Jane+Doe+2400+block+Elm+St+SE+002.jpg'
    grade = match.grade(page(title: 'RIP Jane Doe / shot by police', alt: nil, image: image))

    expect([grade.level, grade.reason])
      .to eq(['medium', "memorial page's picture is named like a scene; check it is of the person"])
  end

  # The four sure picks a person rejected on the contact sheet (GKT-1404),
  # each with its real address and size, renamed to the spec's person.
  it 'no longer offers the rejected sure picks as sure' do
    rejected = {
      'a house' => [page(title: 'Ex-wife: Homeowner trying to ward off intruder', alt: 'Jane Doe home',
                         image: 'https://www.post-gazette.com/resizer/v2/S3V5.jpg?auth=01&width=1280&height=720'),
                    size(1280, 720)],
      'a site background' => [page(title: 'Jane Doe Obituary (1979 - 2019) | Albany, New York', alt: nil,
                                   image: 'https://www.echovita.com/storage-e/obituary_special_imgs/378/meta_img_1.jpg'),
                              nil],
      'a newspaper logo' => [page(title: 'Jane Doe', alt: nil,
                                  image: 'https://bloximages.example.com/itemonline.com/content/tncms/custom/image/74.jpg?resize=600%2C180'),
                             size(600, 180)],
      'a street memorial' => [page(title: 'RIP Jane Doe / shot by police', alt: nil,
                                   image: 'https://blogger.googleusercontent.com/img/b/R/w1200-h630-p/Jane+Doe+2400+block+Elvans+Rd+SE+002+sm.jpg'),
                              size(1200, 630)]
    }
    rejected.each do |what, (shown, shape)|
      grade = match.grade(shown, size: shape)

      expect(grade.nil? || grade.level == 'medium').to be(true), "#{what}: #{grade&.reason}"
    end
  end

  def size(width, height)
    FriendlyPhotos::ImageSize.new(width, height)
  end
end
