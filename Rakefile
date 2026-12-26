# frozen_string_literal: true

# Add your own tasks in files placed in lib/tasks ending in .rake,
# for example lib/tasks/capistrano.rake, and they will automatically be available to Rake.

# The static checks must not load Rails, so skip it when they are the only tasks asked for.
static_only = Rake.application.top_level_tasks.then do |tasks|
  tasks.any? && (tasks - %w[pre_commit:static pre_commit:ci]).empty?
end

unless static_only
  require File.expand_path('config/application', __dir__)
  Rails.application.load_tasks
end

namespace :pre_commit do
  desc 'Static checks (RuboCop on staged content, Brakeman snapshot). Same as the git hook.'
  # rubocop:disable-next Rails/RakeEnvironment -- static checks run without booting Rails
  task :static do
    repo_root = File.expand_path(__dir__)
    require File.join(repo_root, 'lib/ebwiki/pre_commit')
    Ebwiki::PreCommit::Cli.run_static!(repo_root: repo_root)
  end

  desc 'Static checks plus the full RSpec suite (local full check; CI remains authoritative).'
  task full: [:static] do
    Rake::Task['spec'].invoke
  end

  desc 'Reject legacy hooks until the repository launcher is installed.'
  # rubocop:disable-next Rails/RakeEnvironment -- migration guard must not boot Rails
  task :ci do
    abort '[pre-commit] Legacy hook is not supported. ' \
          'Run script/install-pre-commit, then retry the commit.'
  end
end

ENV['NEWRELIC_AGENT_ENABLED'] = 'false'
