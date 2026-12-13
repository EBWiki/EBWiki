# frozen_string_literal: true

require 'rails_helper'
require 'tmpdir'
require_relative 'proof_helpers'

RSpec.describe FriendlyPhotos::Proof::ImageStore do
  include ProofHelpers

  let(:entry) do
    FriendlyPhotos::Proof::Entry.new(person: 'Jane Doe', image_url: 'https://news.example.com/j.jpg',
                                     show_image: true)
  end

  it 'saves the photo under a numbered name' do
    Dir.mktmpdir do |dir|
      result = described_class.new(fetcher: ProofHelpers::FakeImageFetcher.new, dir: dir).fetch(entry, 7)

      expect(result.file).to eq('007.png')
      expect(File.binread(File.join(dir, '007.png'))).to eq("\x89PNG".b)
    end
  end

  it 'keeps the reason a photo could not be fetched' do
    fetcher = ProofHelpers::FakeImageFetcher.new('https://news.example.com/j.jpg' => 'http_403')

    expect(described_class.new(fetcher: fetcher, dir: Dir.tmpdir).fetch(entry, 0).error).to eq('http_403')
  end

  it 'never fetches a photo that is not to be shown' do
    fetcher = ProofHelpers::FakeImageFetcher.new
    hidden = entry.dup.tap { |e| e.show_image = false }

    expect(described_class.new(fetcher: fetcher, dir: Dir.tmpdir).fetch(hidden, 0).error).to eq('not_shown')
    expect(fetcher.asked).to be_empty
  end
end
