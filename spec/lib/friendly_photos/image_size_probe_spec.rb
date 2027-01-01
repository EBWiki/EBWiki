# frozen_string_literal: true

require 'rails_helper'
require_relative 'image_bytes_helpers'
require_relative '../../../lib/friendly_photos/image_size_probe'

RSpec.describe FriendlyPhotos::ImageSizeProbe do
  include ImageBytesHelpers

  let(:card) { 'https://gunmemorial.org/og_image?victimId=1' }

  it 'takes the size from the address without downloading' do
    fetcher = ImageBytesHelpers::FakeImageFetcher.new
    probe = described_class.new(fetcher: fetcher)

    expect(probe.call('https://news.example.com/a.jpg?resize=600%2C180').to_s).to eq('600x180')
    expect(fetcher.calls).to be_empty
  end

  it 'downloads an image once and reads its header' do
    fetcher = ImageBytesHelpers::FakeImageFetcher.new(card => png_bytes(1200, 630))
    probe = described_class.new(fetcher: fetcher)

    expect(2.times.map { probe.call(card).to_s }).to eq(%w[1200x630 1200x630])
    expect(fetcher.calls).to eq([card])
  end

  it 'gives nil, once, when the image cannot be read' do
    fetcher = ImageBytesHelpers::FakeImageFetcher.new(card => 'http_403', 'https://x.example/a' => '<html>')
    probe = described_class.new(fetcher: fetcher)

    expect([probe.call(card), probe.call(card), probe.call('https://x.example/a')]).to eq([nil, nil, nil])
    expect(fetcher.calls).to eq([card, 'https://x.example/a'])
  end

  it 'can be shared between threads' do
    fetcher = ImageBytesHelpers::FakeImageFetcher.new(card => png_bytes(300, 400))
    probe = described_class.new(fetcher: fetcher)

    sizes = Array.new(8) { Thread.new { probe.call(card).to_s } }.map(&:value)
    expect(sizes.uniq).to eq(['300x400'])
  end
end
