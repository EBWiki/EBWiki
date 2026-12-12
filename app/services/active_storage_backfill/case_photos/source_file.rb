# frozen_string_literal: true

module ActiveStorageBackfill
  class CasePhotos
    class SourceFile
      def self.read(case_record)
        file = case_record.avatar.file
        return nil unless file&.exists?

        # Fog can return an empty body when an object disappears after the existence check.
        bytes = file.read.to_s
        return nil if bytes.empty?

        attributes(case_record, file, bytes)
      rescue Excon::Error::NotFound
        nil
      end

      def self.attributes(case_record, file, bytes)
        filename = file.filename.presence || File.basename(case_record[:avatar].to_s)
        {
          bytes: bytes,
          filename: filename,
          content_type: file.content_type.presence || Marcel::MimeType.for(name: filename)
        }
      end
      private_class_method :attributes
    end
  end
end
