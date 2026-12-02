# frozen_string_literal: true

require 'rails_helper'
require 'photo_finder/image_signature'

RSpec.describe PhotoFinder::ImageSignature do
  describe '.content_type' do
    it 'recognises a PNG' do
      png = "\x89PNG\r\n\x1A\n\x00\x00\x00\rIHDR".b
      expect(described_class.content_type(png)).to eq('image/png')
    end

    it 'recognises a JPEG' do
      expect(described_class.content_type("\xFF\xD8\xFF\xE0\x00\x10JFIF".b)).to eq('image/jpeg')
    end

    it 'recognises both GIF versions' do
      expect(described_class.content_type('GIF87a....'.b)).to eq('image/gif')
      expect(described_class.content_type('GIF89a....'.b)).to eq('image/gif')
    end

    it 'recognises a WebP' do
      expect(described_class.content_type("RIFF\x24\x00\x00\x00WEBPVP8 ".b)).to eq('image/webp')
    end

    it 'does not take another RIFF file for a WebP' do
      expect(described_class.content_type("RIFF\x24\x00\x00\x00WAVEfmt ".b)).to be_nil
    end

    it 'returns nil for HTML, text and SVG' do
      expect(described_class.content_type('<!DOCTYPE html><html>')).to be_nil
      expect(described_class.content_type('<svg xmlns="http://www.w3.org/2000/svg"/>')).to be_nil
      expect(described_class.content_type('just some text')).to be_nil
    end

    it 'returns nil for empty, short or missing input' do
      expect(described_class.content_type('')).to be_nil
      expect(described_class.content_type("\xFF\xD8".b)).to be_nil
      expect(described_class.content_type(nil)).to be_nil
    end
  end
end
