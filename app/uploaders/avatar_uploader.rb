# frozen_string_literal: true

require Rails.root.join('lib/friendly_photos/image_header')
require Rails.root.join('lib/friendly_photos/site_avatar')

class AvatarUploader < CarrierWave::Uploader::Base
  include CarrierWave::MiniMagick
  include CarrierWave::ImageOptimizer

  SIDE = FriendlyPhotos::SiteAvatar::SIDE
  UNREADABLE = 'could not be read as a JPG, PNG or GIF photo'
  TOO_SMALL = 'is %<size>s pixels. Case photos must be at least ' \
              "#{SIDE}x#{SIDE} pixels so they fill the case picture without blurring".freeze

  # Refuse a photo before it is kept if it is not a readable image or is too
  # small to fill the case picture. Runs after CarrierWave's own file type
  # check, and whether or not image processing is switched on. Only the
  # editor's upload is checked: the smaller copies made from it (150, 50 and
  # 35 pixels) are meant to be small.
  before :cache, :check_photo_size!

  # Override the directory where uploaded files will be stored.
  # This is a sensible default for uploaders that are meant to be mounted:
  def store_dir
    "uploads/#{model.class.to_s.underscore}/#{mounted_as}/#{model.id}"
  end

  # The case page picture: every photo becomes the same square.
  version :large_avatar do
    process resize_to_fill: [SIDE, SIDE]
    process :optimize
  end
  # The picture on the case edit form.
  version :medium_avatar do
    process resize_to_fill: [150, 150]
    process optimize: [{ quiet: true }]
  end
  version :small_avatar do
    process resize_to_fill: [35, 35]
    process optimize: [{ quiet: true }]
  end
  version :thumb do
    process resize_to_fill: [50, 50]
    process optimize: [{ quiet: true }]
  end

  # File types an editor may upload. CarrierWave 2 reads this name; the old
  # extension_white_list name was never called, so any file got through.
  def extension_allowlist
    %w[jpg jpeg gif png]
  end

  # Add default icon as case avatar
  def default_url(*)
    ActionController::Base.helpers.asset_path('default-user-icon.png')
  end

  private

  def check_photo_size!(new_file)
    return if version_name

    size = FriendlyPhotos::ImageHeader.read(new_file.read.to_s.b)
    raise CarrierWave::IntegrityError, UNREADABLE unless size
    return if FriendlyPhotos::SiteAvatar.fits?(size)

    raise CarrierWave::IntegrityError, format(TOO_SMALL, size: size)
  end
end
