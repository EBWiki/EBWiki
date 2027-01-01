# frozen_string_literal: true

require 'rails_helper'
require_relative '../../../lib/friendly_photos/image_size'

RSpec.describe FriendlyPhotos::ImageSize do
  def size(width, height)
    described_class.new(width, height)
  end

  it 'calls a strip much wider or taller than it is long a banner' do
    expect(size(600, 180)).to be_banner
    expect(size(200, 600)).to be_banner
    expect(size(1200, 630)).not_to be_banner
    expect(size(400, 500)).not_to be_banner
  end

  it 'calls an icon-sized image a banner' do
    expect(size(48, 48)).to be_banner
    expect(size(100, 120)).not_to be_banner
  end

  it 'calls 3:2 and wider a wide picture' do
    expect(size(1280, 720)).to be_wide
    expect(size(1200, 800)).to be_wide
    expect(size(500, 500)).not_to be_wide
    expect(size(600, 800)).not_to be_wide
  end

  it 'compares by its sides and prints as WIDTHxHEIGHT' do
    expect(size(600, 180)).to eq(size(600, 180))
    expect([size(600, 180), size(600, 180)].uniq.size).to eq(1)
    expect(size(600, 180).to_s).to eq('600x180')
  end

  it 'refuses a side that is not a positive whole number' do
    [[0, 10], [10, -1], [10.5, 10], [nil, 10]].each do |width, height|
      expect { size(width, height) }.to raise_error(ArgumentError)
    end
  end
end
