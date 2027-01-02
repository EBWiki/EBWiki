# frozen_string_literal: true

class AvatarUploader < CarrierWave::Uploader::Base
  include CarrierWave::Vips
  include CarrierWave::MiniMagick

  def store_dir
    "uploads/#{model.class.to_s.underscore}/#{mounted_as}/#{model.id}"
  end

  version :large_avatar do
    process resize_and_save: [250, 250]
  end
  version :medium_avatar do
    process resize_and_save: [150, 150]
  end
  version :small_avatar do
    process resize_and_save: [35, 35]
  end
  version :thumb do
    process resize_and_save: [50, 50]
  end

  def extension_allowlist
    %w[jpg jpeg gif png]
  end

  def default_url(*)
    ActionController::Base.helpers.asset_path('default-user-icon.png')
  end

  private

  def resize_and_save(width, height)
    if AvatarVipsProcessing.animated_gif?(file.path)
      resize_animated_gif_to_fill(width, height)
    else
      vips_resize_to_fill_and_save(width, height)
    end
  end

  def vips_resize_to_fill_and_save(width, height)
    vips! do |builder|
      builder
        .resize_to_fill(width, height)
        .custom { |image| AvatarVipsProcessing.convert_to_srgb(image) }
        .custom { |image| AvatarVipsProcessing.strip_png_text_fields(image) }
        .saver(strip: true, quality: 85)
    end
  end

  def resize_animated_gif_to_fill(width, height)
    manipulate! do |image|
      image.combine_options do |command|
        command.coalesce
        command.resize "#{width}x#{height}^"
        command.gravity 'Center'
        command.extent "#{width}x#{height}"
        command.strip
      end
      image
    end
  end
end
