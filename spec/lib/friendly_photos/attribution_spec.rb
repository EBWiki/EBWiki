# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FriendlyPhotos::Attribution do
  def hit(**overrides)
    FriendlyPhotos::Hit.new(
      source: 'wikimedia_commons', title: 'File:Jane_Doe_portrait.jpg',
      image_url: 'https://upload.wikimedia.org/wikipedia/commons/1/1a/Jane_Doe_portrait.jpg',
      page_url: 'https://commons.wikimedia.org/wiki/File:Jane_Doe_portrait.jpg',
      license: 'CC BY 4.0', license_url: 'https://creativecommons.org/licenses/by/4.0/',
      author: 'Jane Photographer', description: 'Jane Doe', likely_mugshot: false,
      **overrides
    )
  end

  it 'keeps the creator, source page and license of a named-creator CC BY photo' do
    expect(described_class.from_hit(hit).to_h).to eq(
      creator: 'Jane Photographer',
      source_url: 'https://commons.wikimedia.org/wiki/File:Jane_Doe_portrait.jpg',
      license: 'CC BY 4.0',
      license_url: 'https://creativecommons.org/licenses/by/4.0/'
    )
  end

  it 'does not save the Wikipedia page image placeholder as the license name' do
    credit = described_class.from_hit(hit(source: 'wikipedia', license: 'Wikipedia page image'))

    expect(credit.license).to be_nil
    expect(credit.license_url).to eq('https://creativecommons.org/licenses/by/4.0/')
  end

  it 'reduces creator markup to plain text and caps its length' do
    credit = described_class.from_hit(hit(author: "<a href='https://x.test'>Jane</a> #{'P' * 300}"))

    expect(credit.creator).to start_with('Jane P')
    expect(credit.creator).not_to include('<a')
    expect(credit.creator.length).to eq(described_class::MAX_TEXT)
  end

  it 'drops a source page or rights link that is not a safe allowed link' do
    credit = described_class.from_hit(
      hit(page_url: 'https://mugshots.example/jane', license_url: 'javascript:alert(1)')
    )

    expect(credit.source_url).to be_nil
    expect(credit.license_url).to be_nil
    expect(credit.license).to eq('CC BY 4.0')
  end

  it 'is empty when nothing can be credited' do
    expect(described_class.new).to be_empty
    expect(described_class.from_hit(hit(author: ' ', license: ''))).not_to be_empty
  end
end
