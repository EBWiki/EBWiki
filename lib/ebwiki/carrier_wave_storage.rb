# frozen_string_literal: true

module EBWiki
  # Builds CarrierWave / Fog configuration from environment variables.
  # Supports local disk, legacy AWS S3, and S3-compatible stores (Cloudflare R2).
  module CarrierWaveStorage
    MODE_FILE = :file
    MODE_AWS_S3 = :aws_s3
    MODE_S3_COMPATIBLE = :s3_compatible

    class << self
      def mode
        return MODE_FILE if use_file_storage?

        s3_compatible? ? MODE_S3_COMPATIBLE : MODE_AWS_S3
      end

      def use_file_storage?
        Rails.env.local? || (Rails.env.staging? && !storage_credentials_present?)
      end

      def storage_credentials_present?
        access_key_id.present? && secret_access_key.present? && bucket.present?
      end

      def s3_compatible?
        endpoint.present?
      end

      def access_key_id
        ENV['STORAGE_ACCESS_KEY_ID'].presence || ENV['AWS_ACCESS_KEY_ID'].presence
      end

      def secret_access_key
        ENV['STORAGE_SECRET_ACCESS_KEY'].presence || ENV['AWS_SECRET_KEY_ID'].presence
      end

      def bucket
        ENV['STORAGE_BUCKET'].presence || ENV['S3_BUCKET'].presence
      end

      def endpoint
        ENV['STORAGE_ENDPOINT'].presence
      end

      def region
        explicit = ENV['STORAGE_REGION'].presence || ENV['S3_REGION'].presence
        return explicit if explicit.present?

        return 'auto' if s3_compatible?

        'us-east-1'
      end

      def fog_credentials
        aws_credential_hash.tap do |base|
          next unless s3_compatible?

          base[:endpoint] = endpoint
          base[:path_style] = true
        end
      end

      def fog_directory
        bucket
      end

      def fog_public?
        !s3_compatible?
      end

      def fog_attributes
        s3_compatible? ? {} : nil
      end

      def active_bucket_label
        bucket.presence || 'unset'
      end

      def apply!(config)
        return apply_file_storage!(config) if use_file_storage?

        apply_fog_storage!(config)
      end

      private

      def aws_credential_hash
        {
          provider: 'AWS',
          aws_access_key_id: access_key_id,
          aws_secret_access_key: secret_access_key,
          region: region
        }
      end

      def apply_file_storage!(config)
        config.storage = :file
        config.enable_processing = false if Rails.env.test?
      end

      def apply_fog_storage!(config)
        config.storage = :fog
        config.fog_credentials = fog_credentials
        config.fog_directory = fog_directory
        config.fog_public = s3_compatible? ? false : fog_public?
        attrs = fog_attributes
        config.fog_attributes = attrs unless attrs.nil?
      end
    end
  end
end
