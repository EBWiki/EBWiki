# frozen_string_literal: true

require 'support/made_up_portrait'

# Stores a drawn portrait through CarrierWave so system specs see real upload files.
module MadeUpPortraitStore
  module_function

  def store!(record, filename:)
    previous_processing = CarrierWave::Uploader::Base.enable_processing
    CarrierWave::Uploader::Base.enable_processing = true

    tempfile = Tempfile.new(['made-up-portrait', '.png'])
    tempfile.binmode
    tempfile.write(MadeUpPortrait.png)
    tempfile.rewind

    uploaded = ActionDispatch::Http::UploadedFile.new(
      tempfile: tempfile,
      filename: filename,
      type: 'image/png'
    )
    record.avatar = uploaded
    record.save!(validate: false)
  ensure
    CarrierWave::Uploader::Base.enable_processing = previous_processing
    tempfile&.close!
  end

  def remove!(record)
    return unless record.persisted?

    dir = Rails.public_path.join("uploads/case/avatar/#{record.id}")
    FileUtils.rm_rf(dir)
  end
end
