# frozen_string_literal: true

# Decides whether a staging deploy may run db:migrate. It checks for pending
# migrations without writing anything, and when some are pending it runs
# scripts/release-backup-gate.sh, which refuses unless a fresh backup receipt
# for the database Rails is about to migrate is in R2. Used by the
# staging:migrate_with_backup_gate task. See infra/staging/MIGRATIONS_ROLLBACK.md.
class StagingMigrationGate
  GATE_SCRIPT = 'scripts/release-backup-gate.sh'

  class Refused < StandardError; end

  def initialize(pool: ActiveRecord::Base.connection_pool, env: ENV,
                 runner: ->(child_env, *command) { system(child_env, *command) })
    @pool = pool
    @env = env
    @runner = runner
  end

  # Returns false when nothing is pending (db:migrate should not run), true
  # when the backup gate accepted the receipt. Raises Refused otherwise.
  def run_migrations?
    # needs_migration? only reads schema_migrations; it never creates it.
    return false unless @pool.migration_context.needs_migration?

    database = target_database
    authorized = @runner.call({ 'BACKUP_GATE_DATABASE' => database }, 'bash', GATE_SCRIPT)
    raise Refused, 'Backup gate refused: pending migrations not run' unless authorized

    true
  end

  private

  # The database Rails will migrate, as Rails resolves it (a ?database= query
  # parameter wins over the URL path, and the name is unescaped).
  def target_database
    database = @pool.db_config.database.to_s
    raise Refused, 'Backup gate refused: Rails reports no database name' if database.empty?

    override = @env['BACKUP_EXPECTED_DATABASE'].to_s
    if !override.empty? && override != database
      raise Refused, "Backup gate refused: BACKUP_EXPECTED_DATABASE is '#{override}', " \
                     "but Rails will migrate '#{database}'"
    end

    database
  end
end
