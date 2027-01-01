# frozen_string_literal: true

require 'rails_helper'
require_relative 'image_bytes_helpers'
require_relative '../../../lib/friendly_photos/image_header'

RSpec.describe FriendlyPhotos::ImageHeader do
  include ImageBytesHelpers

  def size(width, height)
    FriendlyPhotos::ImageSize.new(width, height)
  end

  it 'reads the size of a PNG, GIF and JPEG' do
    expect(described_class.read(png_bytes(1200, 630))).to eq(size(1200, 630))
    expect(described_class.read(gif_bytes(320, 240))).to eq(size(320, 240))
    expect(described_class.read(jpeg_bytes(500, 667))).to eq(size(500, 667))
  end

  it 'reads a progressive JPEG and skips fill bytes between segments' do
    expect(described_class.read(jpeg_bytes(640, 480, frame: 0xC2))).to eq(size(640, 480))
    padded = jpeg_bytes(300, 400).sub("\xFF\xE0".b, "\xFF\xFF\xE0".b)
    expect(described_class.read(padded)).to eq(size(300, 400))
  end

  it 'reads the three kinds of WebP' do
    expect(described_class.read(webp_lossy_bytes(800, 600))).to eq(size(800, 600))
    expect(described_class.read(webp_lossless_bytes(640, 360))).to eq(size(640, 360))
    expect(described_class.read(webp_extended_bytes(1920, 1080))).to eq(size(1920, 1080))
  end

  it 'gives nil for text, an unknown format, or a file cut off before its size' do
    ['<html>', '', nil, 'RIFF0000WAVEfmt '.b, png_bytes(10, 10).byteslice(0, 18),
     jpeg_bytes(10, 10).byteslice(0, 24), png_bytes(0, 10)].each do |bytes|
      expect(described_class.read(bytes)).to be_nil
    end
  end
end
