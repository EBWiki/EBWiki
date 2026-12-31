# frozen_string_literal: true

require_relative 'pre_commit/errors'
require_relative 'pre_commit/git_command'
require_relative 'pre_commit/staged_changes'
require_relative 'pre_commit/snapshot'
require_relative 'pre_commit/rubocop_config_resolver'
require_relative 'pre_commit/rubocop_runner'
require_relative 'pre_commit/brakeman_baseline'
require_relative 'pre_commit/brakeman_runner'
require_relative 'pre_commit/runner'
require_relative 'pre_commit/cli'

module Ebwiki
  module PreCommit
    RUBOCOP_CONFIG_PATHS = %w[
      .rubocop.yml
      .rubocop.yaml
      .rubocop_todo.yml
    ].freeze

    LOCKFILE_PATHS = %w[Gemfile Gemfile.lock].freeze

    RUBY_VERSION_PATHS = %w[.ruby-version].freeze

    # Files whose staged changes require a Brakeman scan of a full app snapshot.
    BRAKEMAN_TRIGGER_GLOBS = [
      'app/**/*.rb',
      'app/views/**/*.{erb,haml,slim}',
      'config/**/*.rb',
      'lib/**/*.rb',
      'db/migrate/**/*.rb',
      'Gemfile',
      'Gemfile.lock',
      '.ruby-version',
      'config/brakeman.yml',
      'config/brakeman.ignore',
      'config/brakeman.baseline.json'
    ].freeze

    # No 'docs/**': Ruby can live there, and RuboCop decides what it lints.
    DOCS_ONLY_GLOBS = [
      '**/*.md',
      'LICENSE',
      'COPYING'
    ].freeze

    def self.rubocop_config_path?(path)
      RUBOCOP_CONFIG_PATHS.include?(path) || File.basename(path).start_with?('.rubocop')
    end
  end
end
