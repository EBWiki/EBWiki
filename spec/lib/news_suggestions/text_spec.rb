# frozen_string_literal: true

require 'rails_helper'
require 'news_suggestions'

RSpec.describe NewsSuggestions::Text do
  describe '.normalize' do
    it 'lowercases, strips accents and turns punctuation into single spaces' do
      expect(described_class.normalize("  José O'Neil-Smith, Jr. ")).to eq('jose o neil smith jr')
    end

    it 'returns an empty string for nil' do
      expect(described_class.normalize(nil)).to eq('')
    end
  end

  describe '.phrase?' do
    it 'matches a name as whole words' do
      expect(described_class.phrase?('Police shot Tamir Rice in Cleveland', 'Tamir Rice')).to be(true)
    end

    it 'ignores case and accents' do
      expect(described_class.phrase?('JOSÉ GARCÍA was killed', 'Jose Garcia')).to be(true)
    end

    it 'does not match part of a longer word' do
      expect(described_class.phrase?('Cleveland Heights council', 'Cleve')).to be(false)
    end

    it 'does not match the words out of order' do
      expect(described_class.phrase?('Rice, Tamir', 'Tamir Rice')).to be(false)
    end

    it 'never matches a blank phrase' do
      expect(described_class.phrase?('anything', '')).to be(false)
      expect(described_class.phrase?('anything', nil)).to be(false)
    end
  end

  describe '.cased' do
    it 'keeps capitals and lines up character for character with .fold' do
      text = 'José Ramírez, NYPD'

      expect(described_class.cased(text)).to eq('Jose Ramirez, NYPD')
      expect(described_class.cased(text).length).to eq(described_class.fold(text).length)
    end

    it 'returns nil when case folding would change the length' do
      expect(described_class.cased('Straße in Berlin')).to be_nil
    end
  end
end
