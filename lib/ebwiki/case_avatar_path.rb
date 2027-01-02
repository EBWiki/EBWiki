# frozen_string_literal: true

module EBWiki
  # Normalizes CarrierWave avatar column values and detects duplicated store paths.
  module CaseAvatarPath
    STORE_SEGMENT = 'uploads/case/avatar'

    module_function

    def malformed?(filename)
      return false if filename.blank?

      filename.to_s.include?("#{STORE_SEGMENT}/")
    end

    # Returns basename-only when the column embeds one or more store_dir prefixes.
    def corrected_filename(filename)
      return nil if filename.blank?

      value = filename.to_s.strip
      return value unless malformed?(value)

      loop do
        prefixed = value[%r{\Auploads/case/avatar/\d+/(.+)\z}, 1]
        break if prefixed.nil?

        value = prefixed
      end

      value
    end

    def object_key(case_id, filename, version_prefix: '')
      "uploads/case/avatar/#{case_id}/#{version_prefix}#{filename}"
    end

    def version_prefixes
      ['', 'large_avatar_', 'medium_avatar_', 'small_avatar_', 'thumb_']
    end
  end
end
