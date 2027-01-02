# frozen_string_literal: true

module EBWiki
  class CaseAvatarBackfill
    # Fog-backed target; constructed only when storage credentials exist.
    class FogTarget
      def initialize(credentials:, bucket:)
        require 'fog/aws'
        connection = Fog::Storage.new(credentials)
        dir = connection.directories
        @directory = dir.get(bucket) || dir.create(key: bucket)
      end

      def write(key, body, content_type: 'application/octet-stream')
        @directory.files.create(key: key, body: body, public: false, content_type: content_type)
      end
    end

    class << self
      def build_fog_target
        return nil unless CarrierWaveStorage.storage_credentials_present?

        FogTarget.new(
          credentials: CarrierWaveStorage.fog_credentials,
          bucket: CarrierWaveStorage.fog_directory
        )
      end
    end
  end
end
