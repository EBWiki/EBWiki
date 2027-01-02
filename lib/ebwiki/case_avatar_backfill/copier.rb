# frozen_string_literal: true

module EBWiki
  class CaseAvatarBackfill
    # Object copy and key ingestion (keeps CaseAvatarBackfill under the class-length limit).
    module Copier
      private

      def copy_version_objects(case_id:, filename:)
        copied = []
        missing = []
        errors = []
        version_keys(case_id, filename).each do |key|
          ingest_key(key, copied, missing, errors)
        end
        [copied, missing, errors]
      end

      def ingest_key(key, copied, missing, errors)
        status = source.object_status(key)
        case status
        when :present
          copy_presence(key, copied, errors)
        when :missing
          missing << key
        end
      rescue SourceError => e
        errors << "#{key}: #{e.message}"
      end

      def copy_presence(key, copied, errors)
        return if !dry_run && target.exists?(key)

        copy_object(key) unless dry_run
        copied << key
      rescue SourceError, FogTarget::TargetError => e
        errors << "#{key}: #{e.message}"
      end

      def copy_object(key)
        body = source.read(key)
        target.upload_object(key, body, content_type: source.content_type(key))
      end

      def version_keys(case_id, filename)
        CaseAvatarPath.version_prefixes.map do |prefix|
          CaseAvatarPath.object_key(case_id, filename, version_prefix: prefix)
        end
      end
    end
  end
end
