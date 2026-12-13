# frozen_string_literal: true

require 'rails_helper'
require_relative 'proof_helpers'

RSpec.describe FriendlyPhotos::Proof::Sections do
  include ProofHelpers

  subject(:sections) do
    described_class.new(news_rows: news_rows, image_rows: [image_row('Brian Penton'),
                                                            image_row('Janet X', status: 'not_found')]).to_a
  end

  let(:news_rows) do
    [news_row('Zed Doe', 'found'), news_row('Aaron Brandon', 'found',
                                            match_reason: 'page is about the person (memorial or obituary)'),
     news_row('Jane Doe', 'unsure', match_reason: 'headline names the person; check the photo is of them'),
     news_row('Kerry Bounsom', 'flagged_only', flagged_scene_or_injury: 'yes'),
     news_row('Bob Roe', 'flagged_only', flagged_booking_photo: 'yes'),
     news_row('Has Photo', 'has_image')]
  end

  def by_key(key)
    sections.find { |section| section.key == key }
  end

  it 'makes the four groups in order' do
    expect(sections.map(&:key)).to eq(%w[news_sure news_check free_check review_only])
  end

  it 'sorts each group by name and shortens the match reason' do
    sure = by_key('news_sure').people

    expect(sure.map(&:person)).to eq(['Aaron Brandon', 'Zed Doe'])
    expect(sure.map(&:reason)).to eq(['memorial or obituary page', 'caption names them'])
    expect(by_key('news_check').people.first.reason).to eq('headline names them')
  end

  it 'carries the case, place and source onto each card' do
    entry = by_key('news_sure').people.first

    expect([entry.case_slug, entry.place, entry.source])
      .to eq(['aaron-brandon', 'Chicago, Illinois · 2017-08-29', 'Chicago News'])
    expect(entry).to be_show_image
  end

  it 'lists free-license photos to check with their license' do
    free = by_key('free_check').people

    expect(free.map(&:person)).to eq(['Brian Penton'])
    expect(free.first.source).to eq('openverse · by-nc-nd')
  end

  it 'names review-only people without drawing their photo, and says why' do
    review = by_key('review_only').people

    expect(review.map(&:person)).to eq(['Bob Roe', 'Kerry Bounsom'])
    expect(review.map(&:show_image?)).to eq([false, false])
    expect(review.map(&:note)).to eq(['booking photo', 'scene or police camera still'])
  end
end
