# frozen_string_literal: true

# Deploy hooks and container images must not run seed, reset, or other tasks that
# change case data on staging or production.
module DeployCommandGuard
  DESTRUCTIVE_DB_TASKS =
    'seed|reset|setup|prepare|drop|purge|schema:load|structure:load|' \
    'migrate:reset|migrate:redo|rollback|truncate_all'
  FORBIDDEN = Regexp.union(
    /db:(#{DESTRUCTIVE_DB_TASKS})/,
    /staging:sample_content/,
    'refresh_staging_from_production'
  )

  REQUIRED_SCAN_PATHS = %w[
    release-tasks.sh
    Procfile
    railway.toml
    Dockerfile
    Dockerfile.railway
  ].freeze

  OPTIONAL_SCAN_PATHS = %w[
    .railway/railway.ts
  ].freeze

  module_function

  def deploy_commands_text(path)
    full = Rails.root.join(path)
    File.readlines(full).reject { |line| line.strip.start_with?('#', '//') }.join
  end
end
