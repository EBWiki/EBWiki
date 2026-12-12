# frozen_string_literal: true

require 'rails_helper'
require 'rich_text_legacy'

RSpec.describe RichTextLegacy do
  describe '.merge' do
    it 'keeps an image when Trix saves text without it' do
      was = '<p>Details</p><img src="/uploads/evidence.jpg" alt="Evidence">'
      now = '<div>Updated details</div>'

      expect(described_class.merge(was, now)).to include('evidence.jpg')
    end

    it 'returns the new markup when no legacy fragments were lost' do
      now = '<div>Only Trix markup</div>'

      expect(described_class.merge('<div>Only Trix markup</div>', now)).to eq now
    end
  end
end