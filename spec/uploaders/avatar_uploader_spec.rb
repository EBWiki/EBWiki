# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AvatarUploader do
  let(:case_record) { create(:case) }
  let(:uploader) { described_class.new(case_record, :avatar) }
  let(:fixture_path) { Rails.root.join('spec/fixtures/files/case_avatar.png') }
  let(:spec_root) { Rails.root.join('tmp/carrierwave-spec') }

  around do |example|
    CarrierWave::Uploader::Base.storage = :file
    CarrierWave::Uploader::Base.enable_processing = true
    CarrierWave::Uploader::Base.root = spec_root
    FileUtils.mkdir_p(spec_root)

    example.run
  ensure
    FileUtils.rm_rf(spec_root)
  end

  it 'creates all four image versions at the expected dimensions' do
    uploader.store!(File.open(fixture_path))

    {
      large_avatar: [250, 250],
      medium_avatar: [150, 150],
      small_avatar: [35, 35],
      thumb: [50, 50]
    }.each do |name, (width, height)|
      version = uploader.send(name)
      path = version.file.path
      expect(path).to be_present

      image = Vips::Image.new_from_file(path)
      expect(image.width).to eq(width)
      expect(image.height).to eq(height)
    end
  end

  it 'allows only image extensions' do
    expect(uploader.extension_allowlist).to match_array(%w[jpg jpeg gif png])
  end
end
