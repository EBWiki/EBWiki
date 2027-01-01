# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CaseResourceLinks do
  describe '.badge_for' do
    it 'returns nothing for a link that has not changed' do
      link = build(:link, created_at: Time.zone.parse('2024-01-01 12:00:00'),
                          updated_at: Time.zone.parse('2024-01-01 12:00:00'))

      expect(described_class.badge_for(link)).to be_nil
    end

    it 'notes when the URL changed after it was added' do
      link = build(:link, created_at: Time.zone.parse('2024-01-01 12:00:00'),
                          updated_at: Time.zone.parse('2024-01-02 12:00:00'))

      expect(described_class.badge_for(link)).to eq('Changed since added')
    end
  end
end
