# frozen_string_literal: true

module ActiveStorageBackfill
  # Copies each Case's CarrierWave avatar original into Active Storage +photo+.
  # Read paths still use +avatar+; safe to re-run (skips cases that already have +photo+ attached).
  class CasePhotos
    include Service

    COUNTS = %i[
      scanned attached skipped_already_attached skipped_blank missing_file
      verified unverified errors
    ].freeze

    def self.call(dry_run: false, limit: nil, verify_copies: false)
      new(dry_run: dry_run, limit: limit, verify_copies: verify_copies).call
    end

    def self.summary_line(counts)
      COUNTS.map { |key| "#{key}=#{counts[key]}" }.join(' ')
    end

    def initialize(dry_run: false, limit: nil, verify_copies: false)
      @dry_run = dry_run
      @limit = limit&.to_i
      @verify_copies = verify_copies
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
      @verify_copies ? verify_copy(case_record, counts) : copy_case(case_record, counts)
    rescue StandardError => e
      counts[:errors] += 1
      log_error(case_record, e)
    end

    def copy_case(case_record, counts)
      identifier = case_record.read_attribute(:avatar)
      return skip_blank!(counts) if identifier.blank?
      return skip_already_attached!(counts) if case_record.photo.attached?

      source = SourceFile.read(case_record)
      return skip_missing!(case_record, counts) unless source

      return if @dry_run

      attach_photo(case_record, identifier, source, counts)
    end

    def verify_copy(case_record, counts)
      if case_record.read_attribute(:avatar).blank? && case_record.default_avatar_url.blank?
        return skip_blank!(counts)
      end

      return counts[:verified] += 1 if matching_copy?(case_record)

      counts[:unverified] += 1
      Rails.logger.warn("[active_storage:verify_case_photo_copies] case_id=#{case_record.id}")
    end

    def matching_copy?(case_record)
      return false unless case_record.photo.attached?

      source = SourceFile.read(case_record)
      source && case_record.photo.download.b == source[:bytes].b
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
    def attach_photo(case_record, identifier, source, counts)
      case_record.with_lock do
        next skip_already_attached!(counts) if case_record.photo.attached?
        raise 'Legacy avatar changed during copy' if case_record[:avatar] != identifier

        blob = upload_photo(source)
        ActiveStorage::Attachment.create!(record: case_record, name: 'photo', blob: blob)
        counts[:attached] += 1
      end
    end

    def upload_photo(source)
      ActiveStorage::Blob.create_and_upload!(
        io: StringIO.new(source[:bytes]),
        filename: source[:filename],
        content_type: source[:content_type]
      )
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
