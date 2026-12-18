# frozen_string_literal: true

require 'rails_helper'
require 'news_suggestions'

RSpec.describe NewsSuggestions::LetterCase do
  let(:case_words) { %w[tamir rice cleveland ohio].to_set }

  describe '.sentence_case?' do
    it 'is true when most counted words are lowercase' do
      expect(described_class.sentence_case?('Tamir Rice Jones wins a swim meet in Cleveland',
                                            ignore: case_words)).to be(true)
    end

    it 'is false for a title-case headline' do
      expect(described_class.sentence_case?('Tamir Rice Shot By Police In Cleveland',
                                            ignore: case_words)).to be(false)
    end

    it 'is false when too few words are left to judge' do
      expect(described_class.sentence_case?('Tamir Rice in Cleveland', ignore: case_words))
        .to be(false)
    end
  end

  describe '.name_continues?' do
    let(:text) { 'Tamir Rice Jones wins' }

    it 'is true when a capitalized word follows after spaces' do
      expect(described_class.name_continues?(text, 'Tamir Rice'.length)).to be(true)
    end

    it 'is false for a lowercase word, punctuation or a word named after the person' do
      expect(described_class.name_continues?('Tamir Rice wins', 10)).to be(false)
      expect(described_class.name_continues?('Tamir Rice, Jones', 10)).to be(false)
      expect(described_class.name_continues?('Tamir Rice Foundation', 10)).to be(false)
    end
  end

  describe '.name_before?' do
    it 'is true for a capitalized given name right before the index' do
      text = 'beats Anthony Washington'

      expect(described_class.name_before?(text, text.index('Washington'), allow: Set.new)).to be(true)
    end

    it 'is false after a lowercase word, a place word, an allowed word or a sentence break' do
      ['shot in Washington', 'rain in Western Washington', 'from Seattle Washington',
       'Florida. Washington'].each do |text|
        index = text.index('Washington')

        expect(described_class.name_before?(text, index, allow: %w[seattle].to_set)).to be(false)
      end
    end
  end
end
