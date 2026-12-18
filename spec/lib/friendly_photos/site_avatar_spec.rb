# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FriendlyPhotos::SiteAvatar do
  def size(width, height)
    FriendlyPhotos::ImageSize.new(width, height)
  end

  it 'is the square the case page shows, set in app/uploaders/avatar_uploader.rb' do
    uploader = File.read(File.expand_path('../../../app/uploaders/avatar_uploader.rb', __dir__))

    expect(described_class::SIDE).to eq(250)
    expect(uploader).to include('resize_to_fill: [SIDE, SIDE]', 'FriendlyPhotos::SiteAvatar::SIDE')
  end

  it 'fits a photo at least 250 pixels on both sides' do
    expect(described_class.fits?(size(250, 250))).to be(true)
    expect(described_class.fits?(size(1200, 800))).to be(true)
  end

  it 'does not fit a photo with either side under 250 pixels' do
    expect(described_class.fits?(size(249, 400))).to be(false)
    expect(described_class.fits?(size(600, 180))).to be(false)
  end

  it 'says how each photo will come out' do
    expect(described_class.note(size(400, 500))).to eq('400x500 cut to 250x250')
    expect(described_class.note(size(200, 200))).to eq('200x200, too small for the 250x250 case photo')
    expect(described_class.note(nil)).to eq('no size')
  end
end
