# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AvatarUploader, type: :uploader do
  let(:uploader) { described_class.new(FactoryBot.build(:case), :avatar) }

  def size_of(path)
    FriendlyPhotos::ImageHeader.read(File.binread(path))
  end

  it 'makes the case page picture the same square as the photo report expects' do
    processors = uploader.large_avatar.class.processors
    expect(processors).to include([:resize_to_fill, [250, 250], nil])
    expect(described_class::SIDE).to eq(FriendlyPhotos::SiteAvatar::SIDE)
  end

  it 'only lets editors upload JPG, PNG and GIF files' do
    expect(uploader.extension_allowlist).to eq(%w[jpg jpeg gif png])
  end

  describe 'accepting a photo' do
    it 'keeps a photo larger than the case picture' do
      uploader.cache!(case_photo('portrait_400x500.png'))
      expect(uploader).to be_cached
    end

    it 'keeps a photo exactly the size of the case picture' do
      uploader.cache!(case_photo('square_250x250.png'))
      expect(uploader).to be_cached
    end

    it 'keeps a JPG wider than it is tall' do
      uploader.cache!(case_photo('landscape_600x300.jpg'))
      expect(uploader).to be_cached
    end
  end

  describe 'refusing a photo' do
    it 'refuses a photo smaller than the case picture and says its size' do
      expect { uploader.cache!(case_photo('small_200x200.png')) }
        .to raise_error(CarrierWave::IntegrityError, /200x200 pixels.*at least 250x250/)
    end

    it 'refuses a photo whose shorter side is under 250 pixels' do
      expect { uploader.cache!(case_photo('short_600x180.gif')) }
        .to raise_error(CarrierWave::IntegrityError, /600x180 pixels/)
    end

    it 'refuses a file type that is not a photo' do
      expect { uploader.cache!(case_photo('notes.txt')) }
        .to raise_error(CarrierWave::IntegrityError, /txt/)
    end

    it 'refuses a file named like a photo that is not one' do
      expect { uploader.cache!(case_photo('renamed_text.png')) }
        .to raise_error(CarrierWave::IntegrityError, described_class::UNREADABLE)
    end
  end

  describe 'with image processing on' do
    around do |example|
      described_class.enable_processing = true
      example.run
    ensure
      described_class.enable_processing = false
    end

    it 'turns a tall photo into the 250x250 case picture' do
      uploader.cache!(case_photo('portrait_400x500.png'))
      expect(size_of(uploader.large_avatar.path).to_s).to eq('250x250')
    end

    it 'turns a wide photo into the same 250x250 square, cut from the middle' do
      uploader.cache!(case_photo('landscape_600x300.jpg'))
      expect(size_of(uploader.large_avatar.path).to_s).to eq('250x250')
      expect(size_of(uploader.medium_avatar.path).to_s).to eq('150x150')
    end

    it 'makes every smaller copy without refusing it for being small' do
      uploader.cache!(case_photo('square_250x250.png'))

      sizes = %i[large_avatar medium_avatar small_avatar thumb].map do |version|
        size_of(uploader.public_send(version).path).to_s
      end
      expect(sizes).to eq(%w[250x250 150x150 35x35 50x50])
    end
  end
end
