# frozen_string_literal: true

namespace :case_avatars do
  desc 'Copy case portraits from legacy blackopswiki into STORAGE_* / S3 (dry-run by default). ' \
       'PASS fix_db=1 to persist malformed avatar filename fixes; PASS execute=1 to copy objects.'
  task backfill: :environment do
    dry_run = !ActiveModel::Type::Boolean.new.cast(ENV.fetch('execute', nil))
    fix_db = ActiveModel::Type::Boolean.new.cast(ENV.fetch('fix_db', nil))

    target = dry_run ? nil : EBWiki::CaseAvatarBackfill.build_fog_target
    if !dry_run && target.nil?
      abort('execute=1 requires STORAGE_* or AWS_* credentials and a bucket')
    end

    regenerator = dry_run ? nil : EBWiki::CaseAvatarVersionRegenerator.new
    report = EBWiki::CaseAvatarBackfill.new(
      dry_run: dry_run,
      fix_db: fix_db,
      target: target,
      regenerator: regenerator
    ).call
    puts report.to_text
  end
end
