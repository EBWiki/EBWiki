# frozen_string_literal: true

require 'support/made_up_portrait'

# Stores a drawn portrait through CarrierWave so system specs see real upload files.
module MadeUpPortraitStore
  module_function

  def store!(record, filename:)
    saved = processing_state
    enable_upload_processing!
    uploaded = build_uploaded_png(filename)
    record.avatar = uploaded
    record.save!(validate: false)
  ensure
    restore_processing!(saved)
    uploaded&.tempfile&.close!
  end

  def build_uploaded_png(filename)
    tempfile = Tempfile.new(['made-up-portrait', '.png'])
    tempfile.binmode
    tempfile.write(MadeUpPortrait.png)
    tempfile.rewind
    ActionDispatch::Http::UploadedFile.new(tempfile: tempfile, filename: filename,
                                           type: 'image/png')
  end

  def processing_state
    { base: CarrierWave::Uploader::Base.enable_processing, avatar: AvatarUploader.enable_processing }
  end

  def enable_upload_processing!
    CarrierWave::Uploader::Base.enable_processing = true
    AvatarUploader.enable_processing = true
  end

  def restore_processing!(saved)
    CarrierWave::Uploader::Base.enable_processing = saved[:base]
    AvatarUploader.enable_processing = saved[:avatar]
  end

  def remove!(record)
    return unless record.persisted?

    dir = Rails.public_path.join("uploads/case/avatar/#{record.id}")
    FileUtils.rm_rf(dir)
  end
end
