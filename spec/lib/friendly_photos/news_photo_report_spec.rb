# frozen_string_literal: true

require 'rails_helper'
require_relative 'news_photo_helpers'

RSpec.describe FriendlyPhotos::NewsPhotoReport do
  include NewsPhotoHelpers

  def finding(order: 0, archive: nil, image: 'https://news.example.com/img/jane-doe.jpg', **html)
    page = FriendlyPhotos::ArticlePage.parse("https://a.example/#{order}", article_html(image: image, **html))
    grade = FriendlyPhotos::NewsMatch.new(news_person([])).grade(page)
    FriendlyPhotos::NewsPhotoSearch::Finding.new(page: page, article_url: page.url, archive_url: archive,
                                                 grade: grade, order: order)
  end

  def report_for(people, answers)
    described_class.new(search: ->(person) { answers.fetch(person.name.display) }).call(people)
  end

  it 'picks a sure photo over an unsure one and an archived copy over nothing' do
    unsure = finding(order: 0, alt: nil)
    archived = finding(order: 1, archive: 'https://web.archive.org/web/1id_/x')
    live = finding(order: 2, image: 'https://news.example.com/img/jane-2.jpg')
    rows = report_for([news_person(['u'])], 'Jane Doe' => FriendlyPhotos::NewsPhotoSearch::Result.new(findings: [unsure, archived, live], tried: 3,
                                                                      reached: 3))

    expect(rows.first.status).to eq('found')
    expect(rows.first.finding).to eq(live)
    expect(rows.first.alternates).to eq([archived, unsure])
  end

  it 'marks a person whose only photos are booking photos' do
    rows = report_for([news_person(['u'])],
                      'Jane Doe' => FriendlyPhotos::NewsPhotoSearch::Result.new(findings: [finding(alt: 'Jane Doe mugshot')], tried: 1, reached: 1))

    expect(rows.first.status).to eq('flagged_only')
  end

  it 'marks a person whose only photo is a police camera still' do
    still = finding(alt: 'Jane Doe', title: 'Watch bodycam footage of Jane Doe')
    rows = report_for([news_person(['u'])],
                      'Jane Doe' => FriendlyPhotos::NewsPhotoSearch::Result.new(findings: [still], tried: 1, reached: 1))

    expect(rows.first.status).to eq('flagged_only')
  end

  it 'keeps an unsure match as unsure' do
    rows = report_for([news_person(['u'])], 'Jane Doe' => FriendlyPhotos::NewsPhotoSearch::Result.new(
      findings: [finding(alt: nil)], tried: 1, reached: 1
    ))

    expect(rows.first.status).to eq('unsure')
  end

  it 'drops an image that turns up for three or more people, as a site default' do
    names = ['Jane Doe', 'John Roe', 'Amy Poe']
    shared = finding(image: 'https://news.example.com/img/share.jpg')
    answers = names.to_h { |name| [name, FriendlyPhotos::NewsPhotoSearch::Result.new(findings: [shared], tried: 1, reached: 1)] }
    rows = report_for(names.map { |name| news_person(['u'], name: name) }, answers)

    expect(rows.map(&:status)).to eq(%w[not_found not_found not_found])
  end

  it 'tells apart no links, pages it could not read and pages with nothing' do
    people = [news_person([], name: 'Jane Doe'), news_person(['u'], name: 'John Roe'),
              news_person(['u'], name: 'Amy Poe'), news_person(['u'], name: 'Al Bee', avatar: 'al.jpg')]
    answers = { 'Jane Doe' => FriendlyPhotos::NewsPhotoSearch::Result.new(findings: [], tried: 0, reached: 0),
                'John Roe' => FriendlyPhotos::NewsPhotoSearch::Result.new(findings: [], tried: 2, reached: 0),
                'Amy Poe' => FriendlyPhotos::NewsPhotoSearch::Result.new(findings: [], tried: 2, reached: 2) }
    rows = report_for(people, answers)

    expect(rows.map(&:status)).to eq(%w[no_links unreachable not_found has_image])
    expect(described_class.counts(rows)).to eq(
      'has_image' => 1, 'found' => 0, 'unsure' => 0, 'flagged_only' => 0, 'unreachable' => 1, 'no_links' => 1,
      'not_found' => 1, 'scene_flagged' => 0, 'people' => 4
    )
  end

  it 'counts scene flags' do
    rows = report_for([news_person(['u'])], 'Jane Doe' => FriendlyPhotos::NewsPhotoSearch::Result.new(
      findings: [finding(alt: 'Jane Doe near the crime scene')], tried: 1, reached: 1
    ))

    expect(described_class.counts(rows)['scene_flagged']).to eq(1)
  end

  it 'adds up why pages could not be read, most common first' do
    answers = { 'Jane Doe' => FriendlyPhotos::NewsPhotoSearch::Result.new(
      findings: [], tried: 2, reached: 0, failures: { 'http_403' => 1, 'http_404' => 1 }
    ), 'John Roe' => FriendlyPhotos::NewsPhotoSearch::Result.new(
      findings: [], tried: 1, reached: 0, failures: { 'http_403' => 1 }
    ) }
    rows = report_for([news_person(['u']), news_person(['u'], name: 'John Roe')], answers)

    expect(described_class.failure_reasons(rows)).to eq('http_403' => 2, 'http_404' => 1)
  end
end
