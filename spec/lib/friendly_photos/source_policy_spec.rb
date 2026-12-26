# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FriendlyPhotos::SourcePolicy do
  describe '.reviewed_portrait_url' do
    let(:portrait) { 'https://upload.wikimedia.org/wikipedia/commons/1/1a/Jane_Doe_portrait.jpg' }

    it 'returns an allowed portrait address trimmed of surrounding spaces' do
      expect(described_class.reviewed_portrait_url("  #{portrait}\n")).to eq(portrait)
    end

    it 'returns nothing for an address on a host the finder does not allow' do
      expect(described_class.reviewed_portrait_url('https://images.example.org/jane.jpg')).to be_nil
    end

    it 'returns nothing for a blank value' do
      expect(described_class.reviewed_portrait_url(nil)).to be_nil
      expect(described_class.reviewed_portrait_url('   ')).to be_nil
    end
  end
end
