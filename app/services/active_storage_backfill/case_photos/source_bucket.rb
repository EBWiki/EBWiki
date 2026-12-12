# frozen_string_literal: true

module ActiveStorageBackfill
  class CasePhotos
    # Fog reports a missing bucket and a missing object the same way on file reads.
    class SourceBucket
      class Missing < StandardError; end

      def self.verify!(uploader)
        return unless uploader.storage == CarrierWave::Storage::Fog

        bucket = uploader.fog_directory
        connection = CarrierWave::Storage::Fog.connection_cache[uploader.fog_credentials] ||=
          ::Fog::Storage.new(uploader.fog_credentials)
        return if connection.directories.get(bucket, max_keys: 1)

        raise Missing, "S3 bucket #{bucket.inspect} does not exist"
      end
    end
  end
end
