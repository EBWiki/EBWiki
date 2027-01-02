# frozen_string_literal: true

module EBWiki
  # Cloudflare R2 rejects x-amz-acl on PUT; fog-aws adds it whenever public= or @acl is set.
  module CarrierWaveR2Acl
    def acl_header
      return {} if EBWiki::CarrierWaveStorage.s3_compatible?

      super
    end
  end

  module FogAwsFileR2Acl
    def public=(new_public)
      if EBWiki::CarrierWaveStorage.s3_compatible?
        @acl = nil
        new_public
      else
        super
      end
    end

    def save(options = {})
      if EBWiki::CarrierWaveStorage.s3_compatible?
        @acl = nil
        options = options.dup
        options.delete('x-amz-acl')
      end
      super
    end
  end

  module FogAwsDirectoryR2Acl
    def public=(new_public)
      if EBWiki::CarrierWaveStorage.s3_compatible?
        @acl = nil
        new_public
      else
        super
      end
    end
  end

  module CarrierWaveR2AclInstall
    module_function

    def apply!
      require 'fog/aws'
      require 'fog/aws/models/storage/file'
      require 'fog/aws/models/storage/directory'
      fog_file = CarrierWave::Storage::Fog::File
      fog_file.prepend(CarrierWaveR2Acl) unless fog_file.ancestors.include?(CarrierWaveR2Acl)

      aws_file = Fog::AWS::Storage::File
      aws_file.prepend(FogAwsFileR2Acl) unless aws_file.ancestors.include?(FogAwsFileR2Acl)

      aws_dir = Fog::AWS::Storage::Directory
      aws_dir.prepend(FogAwsDirectoryR2Acl) unless aws_dir.ancestors.include?(FogAwsDirectoryR2Acl)
    end
  end
end
