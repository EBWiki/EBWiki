# frozen_string_literal: true

require 'mini_magick'

module EBWiki
  # Rebuilds missing resized portrait objects from the legacy original bytes.
  class CaseAvatarVersionRegenerator
    VERSIONS = {
      'large_avatar_' => [250, 250],
      'medium_avatar_' => [150, 150],
      'small_avatar_' => [35, 35],
      'thumb_' => [50, 50]
    }.freeze

    def regenerate_missing_versions(case_id:, filename:, source:, target:, missing_keys:)
      original_key = CaseAvatarPath.object_key(case_id, filename)
      version_missing = missing_keys.reject { |k| k == original_key }
      return [] if version_missing.empty?
      return [] unless source.exists?(original_key)

      bytes = source.read(original_key)
      create_missing_versions(case_id, filename, bytes, version_missing, target)
    end

    def create_missing_versions(case_id, filename, bytes, version_missing, target)
      VERSIONS.each_with_object([]) do |(prefix, dimensions), created|
        key = CaseAvatarPath.object_key(case_id, filename, version_prefix: prefix)
        next unless version_missing.include?(key)

        write_resized(bytes, dimensions, key, target, filename)
        created << key
      end
    end

    private

    def write_resized(bytes, dimensions, key, target, filename)
      image = MiniMagick::Image.read(bytes)
      image.combine_options do |c|
        c.resize "#{dimensions[0]}x#{dimensions[1]}^"
        c.gravity 'center'
        c.extent "#{dimensions[0]}x#{dimensions[1]}"
      end
      target.upload_object(key, image.to_blob, content_type: content_type_for(filename))
    rescue MiniMagick::Error => e
      raise CaseAvatarBackfill::RegenerationError, e.message
    end

    def content_type_for(filename)
      ext = File.extname(filename).downcase
      case ext
      when '.png' then 'image/png'
      when '.gif' then 'image/gif'
      else 'image/jpeg'
      end
    end
  end
end
