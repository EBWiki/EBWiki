# frozen_string_literal: true

namespace :case_avatars do
  desc 'Copy case portraits from legacy blackopswiki (dry-run by default). ' \
       'execute=1 copies objects and enables fix_db writes; fix_db=1 without execute only reports.'
  task backfill: :environment do
    execute = ENV.fetch('execute', '') == '1'
    fix_db = execute && ENV.fetch('fix_db', '') == '1'

    target = execute ? EBWiki::CaseAvatarBackfill.build_fog_target : nil
    if execute && target.nil?
      abort('execute=1 requires STORAGE_* or AWS_* credentials and a bucket')
    end

    regenerator = execute ? EBWiki::CaseAvatarVersionRegenerator.new : nil
    report = EBWiki::CaseAvatarBackfill.new(
      dry_run: !execute,
      fix_db: fix_db,
      target: target,
      regenerator: regenerator
    ).call
    puts report.to_text
  end
end
