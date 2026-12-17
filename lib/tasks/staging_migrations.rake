# frozen_string_literal: true

require 'staging_migration_gate'

namespace :staging do
  desc 'Run pending migrations only after the backup receipt gate accepts a receipt for this commit'
  task migrate_with_backup_gate: :environment do
    if StagingMigrationGate.new.run_migrations?
      Rake::Task['db:migrate'].invoke
    else
      puts 'No pending migrations; db:migrate not run.'
    end
  rescue StagingMigrationGate::Refused => e
    abort e.message
  end
end
