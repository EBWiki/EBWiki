# frozen_string_literal: true

require 'open3'

module Ebwiki
  module PreCommit
    # Opt-in: runs `rubocop --autocorrect` on each staged Ruby file and stages the
    # corrected file before the RuboCop check runs. A file with unstaged edits is
    # left alone, so those edits can't slip into the commit; the check still
    # reports any offense in it. Full-tree RuboCop runs (config or lockfile
    # changes) are not autocorrected.
    class Autocorrector
      ENV_FLAG = 'EBWIKI_PRE_COMMIT_AUTOCORRECT'
      GIT_CONFIG_KEY = 'ebwiki.autocorrect'

      def self.enabled?(git:, env: ENV)
        return env[ENV_FLAG] == '1' if env.key?(ENV_FLAG)

        git.run('config', '--bool', GIT_CONFIG_KEY, allow_failure: true).first.strip == 'true'
      end

      def initialize(repo_root:, git: GitCommand.new(repo_root: repo_root))
        @repo_root = repo_root
        @git = git
        @config_path = File.join(repo_root, '.rubocop.yml')
      end

      # Returns the paths it corrected and re-staged.
      def run(staged:, logger: ->(*) {})
        return [] if staged.skip_reason_for('RuboCop') || staged.rubocop_full_tree?

        staged.rubocop_ruby_paths.filter_map { |path| correct(path, logger) }
      end

      private

      # Returns the path when it was corrected and re-staged, otherwise nil.
      def correct(path, logger)
        if unstaged_changes?(path)
          logger.call(:info, "Autocorrect skipped #{path}: it has unstaged changes.")
          return
        end

        original = @git.blob_at_index(path)
        corrected = original && autocorrected_source(path, original)
        return if corrected.nil? || corrected == original

        stage(path, original, corrected)
        logger.call(:info, "Autocorrected and staged #{path}.")
        path
      end

      # Puts the original content back if staging fails, so the working tree
      # still matches the index and a later run doesn't mistake the fix for an
      # unstaged edit.
      def stage(path, original, corrected)
        file = File.join(@repo_root, path)
        File.write(file, corrected)
        @git.run!('add', '--', path)
      rescue ToolFailedError
        File.write(file, original)
        raise
      end

      def unstaged_changes?(path)
        _stdout, _stderr, status = @git.run('diff', '--quiet', '--', path, allow_failure: true)
        !status.success?
      end

      # With --stdin and --stderr, RuboCop writes only the corrected source to
      # stdout. Exit 1 means offenses remain after correcting; 2 means an error.
      def autocorrected_source(path, content)
        stdout, _stderr, status = Open3.capture3(
          'bundle', 'exec', 'rubocop', '--autocorrect', '--stderr', '--force-exclusion',
          '-c', @config_path, '--stdin', path,
          stdin_data: content,
          chdir: @repo_root
        )
        return nil if status.exitstatus.to_i > 1 || stdout.empty?

        stdout
      end
    end
  end
end
