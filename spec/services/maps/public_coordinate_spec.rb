# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Maps::PublicCoordinate do
  describe '.coarsen' do
    it 'rounds to one decimal place for the public feed' do
      lat, lng = described_class.coarsen(42.6512345, -73.7554321)
      expect(lat).to eq(42.7)
      expect(lng).to eq(-73.8)
    end
  end
end
