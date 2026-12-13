# frozen_string_literal: true

require 'rails_helper'
require 'tmpdir'
require_relative 'proof_helpers'
require_relative '../image_bytes_helpers'

RSpec.describe FriendlyPhotos::Proof::ImageStore do
  include ProofHelpers
  include ImageBytesHelpers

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

  it 'reads the size of the photo it saved' do
    fetcher = ProofHelpers::FakeImageFetcher.new
    fetcher.bodies['https://news.example.com/j.jpg'] = png_bytes(320, 240)

    result = described_class.new(fetcher: fetcher, dir: Dir.mktmpdir).fetch(entry, 0)

    expect(result.image_size.to_s).to eq('320x240')
  end

  it 'leaves the size empty when the saved file is not a readable image' do
    result = described_class.new(fetcher: ProofHelpers::FakeImageFetcher.new, dir: Dir.mktmpdir).fetch(entry, 0)

    expect(result.image_size).to be_nil
  end

  it 'does not save a photo that was too big to download whole, but keeps its size' do
    fetcher = ProofHelpers::FakeImageFetcher.new
    fetcher.bodies['https://news.example.com/j.jpg'] = png_bytes(6149, 7621)
    fetcher.cut << 'https://news.example.com/j.jpg'

    Dir.mktmpdir do |dir|
      result = described_class.new(fetcher: fetcher, dir: dir).fetch(entry, 0)

      expect([result.file, result.error, result.image_size.to_s]).to eq([nil, 'too_large', '6149x7621'])
      expect(Dir.children(dir)).to be_empty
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
