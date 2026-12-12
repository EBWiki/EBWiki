# frozen_string_literal: true

require 'rails_helper'
require 'blank_rich_text'

RSpec.describe BlankRichText do
  describe '.blank?' do
    it 'is true for markup with no text' do
      ['', '<div><br></div>', '<div><!--block--><br>&nbsp;</div>', '<p> </p>', nil].each do |html|
        expect(described_class.blank?(html)).to be(true), "expected #{html.inspect} to be blank"
      end
    end

    it 'is false when any text is present' do
      expect(described_class.blank?('<div>Vigil held</div>')).to be(false)
    end

<<<<<<< HEAD
    it 'is false for an image with no text' do
      html = '<div><img src="https://example.com/photo.jpg"></div>'
=======
    it 'is false when only an image is present' do
      html = '<img src="/uploads/photo.jpg" alt="Scene">'
>>>>>>> 96ffb695 (Preserve legacy case HTML when saving Trix fields)

      expect(described_class.blank?(html)).to be(false)
    end
  end
end
