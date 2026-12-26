# frozen_string_literal: true

require 'bundler'
require 'open3'
require_relative 'rubocop_config_resolver'
require_relative 'rubocop_setup'

module Ebwiki
  module PreCommit
    class RubocopRunner
      # A commit check reads the dependency list; it never installs or rewrites it.
      BUNDLE_ENV = { 'BUNDLE_FROZEN' => 'true', 'BUNDLE_AUTO_INSTALL' => 'false',
                     'RUBOCOP_OPTS' => nil, 'RUBOCOP_TARGET_RUBY_VERSION' => nil }.freeze

      def initialize(repo_root:, git: GitCommand.new(repo_root: repo_root))
        @repo_root = repo_root
        @git = git
      end

      def run(staged:, logger: ->(*) {})
        return skip(logger, staged.skip_reason_for('RuboCop')) if staged.skip_reason_for('RuboCop')

        Snapshot.new(repo_root: @repo_root, git: @git).with_staged_app do |root|
          RubocopSetup.new(root).validate!(staged: staged)
          require 'rubocop'
          next run_full_tree(logger, root) if full_tree?(root, staged)

          run_staged_files(logger, root, staged)
        end
      rescue LoadError => e
        raise ToolMissingError.new(
          'RuboCop is not available. Run `bundle install` in the repo root.',
          instructions: e.message
        )
      end

      private

      def skip(logger, message)
        logger.call(:info, message)
        :skipped
      end

      def full_tree?(root, staged)
        staged.rubocop_full_tree? ||
          RubocopConfigResolver.inherited_change?(root, staged.paths)
      end

      def run_full_tree(logger, root)
        output, success = execute_rubocop(root, ['--format', 'simple', '--force-exclusion'])
        report_result(logger, 'full tree', success, output)
      end

      def run_staged_files(logger, root, staged)
        lintable_paths = staged.lintable_paths
        targets = lintable_paths.empty? ? [] : discover_staged_targets(root, lintable_paths)
        return skip(logger, 'No RuboCop-eligible Ruby paths staged.') if targets.empty?

        args = ['--format', 'simple', '--force-exclusion', '--'] + targets
        output, success = execute_rubocop(root, args)
        report_result(logger, "#{targets.size} staged file(s)", success, output)
      end

      def discover_staged_targets(root, lintable_paths)
        refuse_multiline_paths!(lintable_paths)

        stdout, stderr, status = capture_rubocop(root, ['--list-target-files'])
        unless status.success?
          raise ToolFailedError.new('RuboCop failed discovering targets.',
                                    instructions: stdout + stderr)
        end

        staged_set = lintable_paths.to_set
        # chomp, not strip: a leading or trailing space is part of the file name.
        stdout.each_line.map(&:chomp).select { |path| staged_set.include?(path) }
      end

      def refuse_multiline_paths!(paths)
        unsafe = paths.select { |path| path.include?("\n") || path.include?("\r") }
        return if unsafe.empty?

        raise ToolFailedError.new(
          'RuboCop target discovery cannot safely verify filenames containing line breaks.',
          instructions: 'Rename staged path(s) without line breaks: ' \
                        "#{unsafe.map(&:inspect).join(', ')}"
        )
      end

      def execute_rubocop(root, args)
        stdout, stderr, status = capture_rubocop(root, args)
        [stdout + stderr, status.success?]
      end

      def capture_rubocop(root, args)
        gemfile = File.join(root, 'Gemfile')
        unless File.file?(gemfile)
          return Open3.capture3(BUNDLE_ENV, 'bundle', 'exec', 'rubocop', *args, chdir: root)
        end

        env = BUNDLE_ENV.merge(local_bundle_env, 'BUNDLE_GEMFILE' => gemfile)
        Bundler.with_unbundled_env do
          Open3.capture3(env, 'bundle', 'exec', 'rubocop', *args, chdir: root)
        end
      end

      # The snapshot has no .bundle/config, so hand the child the repository's install settings.
      # The path is made absolute, or Bundler would look for the gems inside the snapshot.
      def local_bundle_env
        config = File.expand_path(ENV.fetch('BUNDLE_APP_CONFIG', '.bundle'), @repo_root)
        settings = Bundler::Settings.new(config)
        env = {}
        path = settings[:path]
        env['BUNDLE_PATH'] = File.expand_path(path.to_s, @repo_root) if path
        %i[without with].each do |key|
          groups = Array(settings[key])
          env["BUNDLE_#{key.upcase}"] = groups.join(':') unless groups.empty?
        end
        env
      end

      def report_result(logger, scope_label, success, output)
        return logger.call(:info, "RuboCop passed (#{scope_label}).") || :passed if success

        logger.call(:error, output)
        raise ToolFailedError.new('RuboCop reported offenses on staged content.',
                                  instructions: output)
      end
    end
  end
end
