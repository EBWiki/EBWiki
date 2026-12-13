# frozen_string_literal: true

require 'rails_helper'
require_relative 'proof_helpers'

RSpec.describe FriendlyPhotos::Proof::ContactSheet do
  let(:result) { FriendlyPhotos::Proof::ImageStore::Result }
  let(:entry) do
    FriendlyPhotos::Proof::Entry.new(person: 'Jane <b>Doe</b>', case_slug: 'jane-doe', place: 'Albany, New York',
                                     image_url: 'https://news.example.com/j.jpg', source: 'Albany News',
                                     reason: 'caption names them', show_image: true)
  end

  def section(people)
    FriendlyPhotos::Proof::Sections::Section.new(key: 'news_sure', title: 'Sure', people: people)
  end

  it 'draws each photo beside the name, case, place, source and reason, escaping the text' do
    html = described_class.new(section([entry]), [result.new(file: '000.png')]).to_html

    expect(html).to include('<img src="000.png"', 'Jane &lt;b&gt;Doe&lt;/b&gt;', 'jane-doe', 'Albany, New York',
                            'Albany News', 'caption names them', 'Sure (1)')
    expect(html).not_to include('<b>Doe</b>')
  end

  it 'draws every photo as the same 250x250 square and says how each will come out' do
    big = FriendlyPhotos::ImageSize.new(640, 480)
    small = FriendlyPhotos::ImageSize.new(120, 160)
    html = described_class.new(section([entry, entry, entry]),
                               [result.new(file: '000.jpg', image_size: big), result.new(file: '001.jpg', image_size: small),
                                result.new(file: '002.jpg')]).to_html

    expect(html).to include('width: 250px; height: 250px; object-fit: cover;', 'object-position: center;')
    expect(html).to include('<div class="size">640x480 cut to 250x250</div>')
    expect(html).to include('<div class="size small">120x160, too small for the 250x250 case photo</div>')
    expect(html).to include('<div class="size small">no size</div>')
  end

  it 'says why a photo is missing' do
    hidden = entry.dup.tap { |e| e.note = 'booking photo' }
    html = described_class.new(section([entry, hidden]),
                               [result.new(error: 'http_403'), result.new(error: 'not_shown')]).to_html

    expect(html).to include('photo didn&#39;t load (http_403)', 'booking photo')
    expect(html).not_to include('<img')
  end

  it 'says when a photo was too big to preview, with its size' do
    huge = FriendlyPhotos::ImageSize.new(6149, 7621)
    html = described_class.new(section([entry]), [result.new(error: 'too_large', image_size: huge)]).to_html

    expect(html).to include('photo too big to preview here (6149x7621)')
    expect(html).not_to include('<img')
  end

  it 'sizes the page to fit every card, four to a row' do
    nine = described_class.new(section([entry] * 9), [result.new(file: 'a.png')] * 9)
    empty = described_class.new(section([]), [])

    expect(nine.width).to eq((4 * 280) + (5 * 16))
    expect(nine.height).to eq(90 + (3 * (430 + 16)) + 16)
    expect(empty.height).to eq(90 + 430 + 16 + 16)
    expect(empty.to_html).to include('No one in this group.')
  end
end
