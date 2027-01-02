# frozen_string_literal: true

require 'support/made_up_portrait'

# Writes portrait files under CarrierWave.root for system specs (file storage).
module MadeUpPortraitStore
  VERSION_PREFIXES = %w[large_avatar_ medium_avatar_ small_avatar_ thumb_].freeze

  module_function

  def store!(record, filename:)
    record.update_columns(avatar: filename) # rubocop:disable Rails/SkipsModelValidations
    portrait_directory(record).tap do |directory|
      FileUtils.mkdir_p(directory)
      write_portrait_files(directory, filename, MadeUpPortrait.png)
    end
    record.reload
  end

  def portrait_directory(record)
    Pathname.new(CarrierWave.root).join('uploads/case/avatar', record.id.to_s)
  end

  def write_portrait_files(directory, filename, bytes)
    File.binwrite(directory.join(filename), bytes)
    VERSION_PREFIXES.each do |prefix|
      File.binwrite(directory.join("#{prefix}#{filename}"), bytes)
    end
  end

  def store_via_upload!(record, filename:)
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

    FileUtils.rm_rf(portrait_directory(record))
  end
end
