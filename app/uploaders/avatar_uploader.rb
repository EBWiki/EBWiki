# frozen_string_literal: true

class AvatarUploader < CarrierWave::Uploader::Base
  include CarrierWave::Vips

  def store_dir
    "uploads/#{model.class.to_s.underscore}/#{mounted_as}/#{model.id}"
  end

  version :large_avatar do
    process resize_to_fill: [250, 250]
    process :optimize_save
  end
  version :small_avatar do
    process resize_to_fill: [35, 35]
    process :optimize_save
  end
  version :medium_avatar do
    process resize_to_fill: [150, 150]
    process :optimize_save
  end
  version :thumb do
    process resize_to_fill: [50, 50]
    process :optimize_save
  end

  def extension_allowlist
    %w[jpg jpeg gif png]
  end

  def default_url(*)
    ActionController::Base.helpers.asset_path('default-user-icon.png')
  end

  private

  def optimize_save
    vips! do |builder|
      builder.saver(strip: true, quality: 85)
    end
  end
end
