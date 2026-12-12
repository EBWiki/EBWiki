# frozen_string_literal: true

namespace :active_storage do
  require_persistent_storage = lambda do
    next unless Rails.env.production? || Rails.env.staging?
    next if Rails.configuration.active_storage.service == :amazon

    abort 'Configure S3 for Active Storage before copying or verifying case photos.'
  end

  desc 'Backfill Case photos from CarrierWave avatars (DRY_RUN=1, LIMIT=n, ALLOW_MISSING=1)'
  task backfill_case_photos: :environment do
    require_persistent_storage.call

    dry_run = ENV['DRY_RUN'].to_s == '1'
    limit = ENV['LIMIT'].presence
    allow_missing = ENV['ALLOW_MISSING'].to_s == '1'

    counts = ActiveStorageBackfill::CasePhotos.call(dry_run: dry_run, limit: limit)
    puts ActiveStorageBackfill::CasePhotos.summary_line(counts)

    exit 1 if counts[:errors].to_i.positive?
    exit 1 if counts[:missing_file].to_i.positive? && !allow_missing
  end

  desc 'Verify that each legacy case photo has a readable copy with the same bytes'
  task verify_case_photo_copies: :environment do
    require_persistent_storage.call

    counts = ActiveStorageBackfill::CasePhotos.call(verify_copies: true)
    puts ActiveStorageBackfill::CasePhotos.summary_line(counts)

    exit 1 if counts.values_at(:unverified, :errors).any?(&:positive?)
  end
end
