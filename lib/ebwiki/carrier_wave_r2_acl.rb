# frozen_string_literal: true

module EBWiki
  # Cloudflare R2 rejects x-amz-acl; CarrierWave sets it for provider AWS.
  module CarrierWaveR2Acl
    def acl_header
      return {} if EBWiki::CarrierWaveStorage.s3_compatible?

      super
    end
  end
end

CarrierWave::Storage::Fog::File.prepend(EBWiki::CarrierWaveR2Acl)
