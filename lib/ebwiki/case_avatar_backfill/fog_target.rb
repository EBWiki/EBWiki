# frozen_string_literal: true

module EBWiki
  class CaseAvatarBackfill
    class TargetError < StandardError; end

    # Fog-backed target; constructed only when storage credentials exist.
    class FogTarget
      FORBIDDEN_BUCKET_FRAGMENTS = %w[blackopswiki ebwiki-staging-placeholder].freeze

      def self.guard_bucket!(bucket)
        normalized = bucket.to_s.downcase
        return bucket if FORBIDDEN_BUCKET_FRAGMENTS.none? { |frag| normalized.include?(frag) }

        raise TargetError, "refusing to write to legacy or placeholder bucket #{bucket}"
      end

      def initialize(credentials:, bucket:)
        self.class.guard_bucket!(bucket)
        require 'fog/aws'
        connection = Fog::Storage.new(credentials)
        dir = connection.directories
        @directory = dir.get(bucket)
        return if @directory

        raise TargetError, "bucket #{bucket} not found (refusing to create buckets)"
      end

      def exists?(key)
        @directory.files.get(key).present?
      rescue Excon::Error::NotFound
        false
      end

      def upload_object(key, body, content_type: 'application/octet-stream')
        return if exists?(key)

        attrs = { key: key, body: body, content_type: content_type }
        attrs[:public] = false unless CarrierWaveStorage.s3_compatible?
        @directory.files.create(attrs)
      end
    end

    class << self
      def build_fog_target
        return nil unless CarrierWaveStorage.storage_credentials_present?

        bucket = CarrierWaveStorage.fog_directory
        FogTarget.new(
          credentials: CarrierWaveStorage.fog_credentials,
          bucket: bucket
        )
      end
    end
  end
end
