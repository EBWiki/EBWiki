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

    it 'is true for markup holding only characters that show nothing' do
      ["<div>\u200B</div>", "<p> \u2060\uFEFF </p>", '<div>&#8203;<br></div>'].each do |html|
        expect(described_class.blank?(html)).to be(true), "expected #{html.inspect} to be blank"
      end
    end

    it 'is true for an image whose source the sanitizer removes' do
      expect(described_class.blank?('<div><img src="javascript:void(0)"></div>')).to be(true)
    end

    it 'is true when the only text is inside style or script' do
      ['<div><style>p{}</style></div>', '<div><script>var a;</script><br></div>'].each do |html|
        expect(described_class.blank?(html)).to be(true), "expected #{html.inspect} to be blank"
      end
    end

    it 'is false when such characters sit inside text' do
      expect(described_class.blank?("<div>Vigil\u200Bheld</div>")).to be(false)
    end
  end

  describe '.only_whitespace_edges_differ?' do
    it 'treats CRLF, CR and LF as the same line break' do
      expect(described_class.only_whitespace_edges_differ?("a\r\nb\r\nc", "a\nb\rc")).to be(true)
    end

    it 'is false when the text differs or a value is missing' do
      expect(described_class.only_whitespace_edges_differ?("a\r\nb", "a\nc")).to be(false)
      expect(described_class.only_whitespace_edges_differ?(nil, 'a')).to be(false)
      expect(described_class.only_whitespace_edges_differ?('a', nil)).to be(false)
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

    it 'allows unrelated updates when a legacy markup-only overview ends with a newline' do
      record = create(:case)
      record.update_column(:overview, "<p><br></p>\n")
      record.reload

      expect(record.update(title: 'Corrected title', overview: "<p><br></p>\r\n")).to be(true)
      expect(record.reload.overview).to eq("<p><br></p>\n")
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

    it 'rejects a required overview holding only a zero-width space' do
      record = build(:case, overview: "<div>\u200B</div>")

      expect(record.valid?).to be(false)
      expect(record.errors[:overview]).to include('An overview of the case is required')
    end

    it 'clears an optional field holding only a zero-width space' do
      record = build(:case, litigation: "<div>\u200B</div>")

      expect(record.valid?).to be(true)
      expect(record.litigation).to be_nil
    end

    it 'keeps the stored line breaks when a submission changes only those' do
      stored = "<h2>Background</h2>\n<p>First line\nsecond line</p>"
      record = create(:case, overview: stored)

      submitted = stored.gsub("\n", "\r\n")
      expect(record.update(title: 'Corrected title', overview: submitted)).to be(true)
      expect(record.reload.overview).to eq(stored)
    end

    it 'saves a real edit that arrives with CRLF line breaks' do
      record = create(:case, overview: "<p>First line\nsecond line</p>")

      expect(record.update(overview: "<p>First line\r\nthird line</p>")).to be(true)
      expect(record.reload.overview).to eq("<p>First line\r\nthird line</p>")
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
