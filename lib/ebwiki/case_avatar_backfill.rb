# frozen_string_literal: true

require 'net/http'
require 'uri'

module EBWiki
  # Copies case portrait objects from the legacy blackopswiki bucket into the configured target store.
  class CaseAvatarBackfill
    LEGACY_HOST = 'blackopswiki.s3.amazonaws.com'
    LEGACY_REGION = 'us-east-1'

    Result = Data.define(
      :case_id,
      :avatar_column,
      :corrected_filename,
      :malformed,
      :skipped_reason,
      :copied_keys,
      :missing_keys,
      :regenerated_keys,
      :db_fix_proposed
    )

    Report = Data.define(:results, :dry_run, :fix_db) do
      def to_text
        lines = []
        lines << "Case avatar backfill (dry_run=#{dry_run}, fix_db=#{fix_db})"
        lines << "cases scanned: #{results.size}"
        lines << "would copy objects: #{results.sum { |r| r.copied_keys.size }}"
        lines << "missing on source: #{results.sum { |r| r.missing_keys.size }}"
        lines << "malformed paths: #{results.count(&:malformed)}"
        malformed = results.select(&:malformed)
        malformed.first(20).each do |row|
          lines << "  case #{row.case_id}: #{row.avatar_column.inspect} -> #{row.corrected_filename.inspect}"
        end
        lines << '  ...' if malformed.size > 20
        lines.join("\n")
      end
    end

    def initialize(
      source: nil,
      target: nil,
      dry_run: true,
      fix_db: false,
      regenerator: nil,
      scope: Case.all
    )
      @source = source || HttpLegacySource.new
      @target = target
      @dry_run = dry_run
      @fix_db = fix_db
      @regenerator = regenerator
      @scope = scope
    end

    def call
      results = []
      each_case { |this_case| results << process_case(this_case) }
      Report.new(results: results, dry_run: @dry_run, fix_db: @fix_db)
    end

    private

    attr_reader :source, :target, :dry_run, :fix_db, :regenerator, :scope

    def each_case(&)
      if scope.respond_to?(:find_each)
        scope.find_each(&)
      else
        scope.each(&)
      end
    end

    def process_case(this_case)
      skip = skip_reason(this_case)
      if skip
        return Result.new(
          case_id: this_case.id,
          avatar_column: this_case.read_attribute(:avatar),
          corrected_filename: nil,
          malformed: false,
          skipped_reason: skip,
          copied_keys: [],
          missing_keys: [],
          regenerated_keys: [],
          db_fix_proposed: false
        )
      end

      raw = this_case.read_attribute(:avatar).to_s
      corrected = CaseAvatarPath.corrected_filename(raw)
      malformed = CaseAvatarPath.malformed?(raw)
      db_fix = malformed && fix_db && !dry_run

      this_case.update_column(:avatar, corrected) if db_fix

      copied = []
      missing = []
      regenerated = []

      original_key = CaseAvatarPath.object_key(this_case.id, corrected)
      CaseAvatarPath.version_prefixes.each do |prefix|
        key = CaseAvatarPath.object_key(this_case.id, corrected, version_prefix: prefix)
        if source.exists?(key)
          copy_object(key) unless dry_run
          copied << key
        else
          missing << key
        end
      end

      if !dry_run && target && regenerator && copied.include?(original_key)
        regenerated.concat(
          regenerator.regenerate_missing_versions(
            case_id: this_case.id,
            filename: corrected,
            source: source,
            target: target,
            missing_keys: missing
          )
        )
        missing.reject! { |k| regenerated.include?(k) }
      end

      Result.new(
        case_id: this_case.id,
        avatar_column: raw,
        corrected_filename: corrected,
        malformed: malformed,
        skipped_reason: nil,
        copied_keys: copied,
        missing_keys: missing,
        regenerated_keys: regenerated,
        db_fix_proposed: malformed && (fix_db || dry_run)
      )
    end

    def skip_reason(this_case)
      return 'no_avatar_column' if this_case.read_attribute(:avatar).blank?
      return 'photo_removed' if this_case.photo_removed?
      return 'photo_hidden' if this_case.photo_hidden?

      nil
    end

    def copy_object(key)
      body = source.read(key)
      target.write(key, body, content_type: source.content_type(key))
    end

    # Read-only HTTP access to public legacy objects.
    class HttpLegacySource
      def exists?(key)
        head(key).code.to_i == 200
      rescue StandardError
        false
      end

      def read(key)
        response = get(key)
        raise "missing #{key} (#{response.code})" unless response.code.to_i == 200

        response.body
      end

      def content_type(key)
        head(key)['content-type']
      end

      private

      def head(key)
        uri = object_uri(key)
        Net::HTTP.start(uri.host, uri.port, use_ssl: true) do |http|
          http.request(Net::HTTP::Head.new(uri))
        end
      end

      def get(key)
        uri = object_uri(key)
        Net::HTTP.start(uri.host, uri.port, use_ssl: true) do |http|
          http.request(Net::HTTP::Get.new(uri))
        end
      end

      def object_uri(key)
        URI("https://#{CaseAvatarBackfill::LEGACY_HOST}/#{key}")
      end
    end

    # Fog-backed target; constructed only when credentials exist.
    class FogTarget
      def initialize(credentials:, bucket:)
        require 'fog/aws'
        @directory = Fog::Storage.new(credentials).directories.get(bucket) ||
                     Fog::Storage.new(credentials).directories.create(key: bucket)
      end

      def write(key, body, content_type: 'application/octet-stream')
        @directory.files.create(key: key, body: body, public: false, content_type: content_type)
      end
    end

    def self.build_fog_target
      return nil unless CarrierWaveStorage.storage_credentials_present?

      FogTarget.new(
        credentials: CarrierWaveStorage.fog_credentials,
        bucket: CarrierWaveStorage.fog_directory
      )
    end
  end
end
