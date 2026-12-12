# frozen_string_literal: true

module ActiveStorageBackfill
  # Copies each Case's CarrierWave avatar original into Active Storage +photo+.
  # Read paths still use +avatar+; safe to re-run (skips cases that already have +photo+ attached).
  class CasePhotos
    include Service

    # fog's per-object HEAD returns nil for a missing bucket and a missing object
    # alike. Checking the bucket once before scanning makes a missing bucket fail
    # the run instead of showing up as waivable missing_file counts.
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

    COUNTS = %i[
      scanned
      attached
      skipped_already_attached
      skipped_blank
      missing_file
      errors
    ].freeze

    def self.call(dry_run: false, limit: nil)
      new(dry_run: dry_run, limit: limit).call
    end

    def self.summary_line(counts)
      COUNTS.map { |key| "#{key}=#{counts[key]}" }.join(' ')
    end

    def initialize(dry_run: false, limit: nil)
      @dry_run = dry_run
      @limit = limit&.to_i
    end

    def call
      SourceBucket.verify!(Case.uploaders[:avatar])
      counts = COUNTS.index_with { 0 }

      relation = Case.order(:id)
      relation = relation.limit(@limit) if @limit&.positive?

      relation.find_each do |case_record|
        counts[:scanned] += 1
        process_case(case_record, counts)
      end

      log_summary(counts)
      counts
    end

    private

    def process_case(case_record, counts)
      return skip_blank!(counts) if case_record.read_attribute(:avatar).blank?
      return skip_already_attached!(counts) if case_record.photo.attached?

      source = source_file(case_record)
      return skip_missing!(case_record, counts) unless source

      return if @dry_run

      attach_photo(case_record, source, counts)
    rescue StandardError => e
      counts[:errors] += 1
      log_error(case_record, e)
    end

    def skip_blank!(counts)
      counts[:skipped_blank] += 1
    end

    def skip_missing!(case_record, counts)
      counts[:missing_file] += 1
      log_missing(case_record)
    end

    def skip_already_attached!(counts)
      counts[:skipped_already_attached] += 1
    end

    # attach(io:) saves the attachment before uploading, so a failed upload
    # would leave a photo with no bytes that reruns skip. Upload first, then
    # attach the stored blob.
    def attach_photo(case_record, source, counts)
      blob = ActiveStorage::Blob.create_and_upload!(
        io: StringIO.new(source[:bytes]),
        filename: source[:filename],
        content_type: source[:content_type]
      )
      case_record.photo.attach(blob)
      counts[:attached] += 1
    end

    def source_file(case_record)
      file = case_record.avatar.file
      return nil unless file&.exists?

      # fog-aws turns an object deleted between the HEAD check and the GET into
      # an empty body, so an empty read means the original is gone.
      bytes = file.read.to_s
      return nil if bytes.empty?

      source_attributes(case_record, file, bytes)
    # Only a missing S3 object counts as a missing file. Timeouts, socket
    # errors and other HTTP statuses propagate and are counted as errors.
    rescue Excon::Error::NotFound
      nil
    end

    def source_attributes(case_record, file, bytes)
      filename = file.filename.presence || File.basename(case_record.read_attribute(:avatar).to_s)

      {
        bytes: bytes,
        filename: filename,
        content_type: file.content_type.presence || Marcel::MimeType.for(name: filename)
      }
    end

    def log_error(case_record, error)
      Rails.logger.error(
        '[active_storage:backfill_case_photos] ' \
        "case_id=#{case_record.id} error=#{error.class}: #{error.message}"
      )
    end

    def log_missing(case_record)
      Rails.logger.warn(
        '[active_storage:backfill_case_photos] ' \
        "case_id=#{case_record.id} missing CarrierWave avatar file"
      )
    end

    def log_summary(counts)
      line = self.class.summary_line(counts)
      Rails.logger.info("[active_storage:backfill_case_photos] #{line}")
    end
  end
end
