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

    it 'is true for an image tag with no source' do
      ['<div><img></div>', '<div><img src=""></div>', '<div><img src="  "></div>'].each do |html|
        expect(described_class.blank?(html)).to be(true), "expected #{html.inspect} to be blank"
      end
    end

    it 'is false for an image with no text' do
      html = '<div><img src="https://example.com/photo.jpg"></div>'

      expect(described_class.blank?(html)).to be(false)
    end
  end

  describe '.clear_blank_rich_text' do
    it 'allows unrelated updates on a persisted case with a legacy markup-only overview' do
      record = create(:case)
      record.update_column(:overview, '<p><br></p>')
      record.reload

      expect(record.update(title: 'Corrected title')).to be(true)
      expect(record.reload.title).to eq('Corrected title')
      expect(record.overview).to eq('<p><br></p>')
    end

    it 'still rejects newly submitted blank HTML on an existing case' do
      record = create(:case)

      expect(record.update(overview: '<div><br></div>')).to be(false)
      expect(record.errors[:overview]).to include('An overview of the case is required')
    end

    it 'still rejects blank HTML on a new case' do
      record = build(:case, overview: '<div><br></div>')

      expect(record.valid?).to be(false)
      expect(record.overview).to be_nil
    end
  end

  describe '#preserving_blank_rich_text' do
    it 'skips clearing only inside the block and resets even on error' do
      record = build(:case, overview: '<div><br></div>')

      expect(record.valid?).to be(false)
      expect(record.overview).to be_nil

      record.overview = '<div><br></div>'
      valid_during_block = record.preserving_blank_rich_text { record.valid? }
      expect(valid_during_block).to be(true)
      expect(record.overview).to eq('<div><br></div>')

      expect do
        record.preserving_blank_rich_text { raise StandardError, 'boom' }
      end.to raise_error(StandardError, 'boom')

      expect(record.valid?).to be(false)
      expect(record.overview).to be_nil
    end
  end
end
