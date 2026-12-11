# frozen_string_literal: true

# Keeps Active Storage +photo+ aligned with CarrierWave +avatar+ on case saves.
module CasePhotoSync
  module_function

  def apply(case_record)
    avatar_change = case_record.previous_changes['avatar']
    return unless avatar_change

    if avatar_change.last.blank?
      case_record.photo.purge if case_record.photo.attached?
    else
      attach_from_avatar(case_record)
    end
  end

  def attach_from_avatar(case_record)
    source = avatar_source(case_record)
    return unless source

    case_record.photo.purge if case_record.photo.attached?
    case_record.photo.attach(
      io: StringIO.new(source[:bytes]),
      filename: source[:filename],
      content_type: source[:content_type]
    )
  end

  def avatar_source(case_record)
    file = case_record.avatar.file
    return nil unless file&.exists?

    filename = file.filename.presence || File.basename(case_record[:avatar].to_s)

    {
      bytes: file.read,
      filename: filename,
      content_type: file.content_type.presence || Marcel::MimeType.for(name: filename)
    }
  rescue Excon::Error::NotFound
    nil
  end
end
