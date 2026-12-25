# frozen_string_literal: true

require 'bundler'
require 'open3'
require 'pathname'
require 'yaml'

module Ebwiki
  module PreCommit
    class RubocopRunner
      # A commit check reads the dependency list; it never installs or rewrites it.
      BUNDLE_ENV = { 'BUNDLE_FROZEN' => 'true', 'BUNDLE_AUTO_INSTALL' => 'false' }.freeze

      def initialize(repo_root:, git: GitCommand.new(repo_root: repo_root))
        @repo_root = repo_root
        @git = git
      end

      def run(staged:, logger: ->(*) {})
        return skip(logger, staged.skip_reason_for('RuboCop')) if staged.skip_reason_for('RuboCop')

        require 'rubocop'
        Snapshot.new(repo_root: @repo_root, git: @git).with_staged_app do |root|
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
        staged.rubocop_full_tree? || staged.paths.intersect?(inherited_config_paths(root))
      end

      # Every file reached through inherit_from, at any depth, from a RuboCop config in the copy.
      def inherited_config_paths(root)
        queue = Dir.glob('**/.rubocop*', File::FNM_DOTMATCH, base: root)
        found = []
        until queue.empty?
          (inherit_from_entries(root, queue.shift) - found).each do |path|
            found << path
            queue << path
          end
        end
        found
      end

      def inherit_from_entries(root, config_path)
        file = File.join(root, config_path)
        return [] unless File.file?(file)

        parsed = YAML.safe_load_file(file, permitted_classes: [Regexp, Symbol], aliases: true)
        return [] unless parsed.is_a?(Hash)

        Array(parsed['inherit_from']).grep(String).grep_v(%r{\Ahttps?://}).map do |entry|
          Pathname.new(File.join(File.dirname(config_path), entry)).cleanpath.to_s
        end
      rescue Psych::Exception
        [] # RuboCop loads the same file next and reports what is wrong with it.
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
        stdout, stderr, status = capture_rubocop(root, ['--list-target-files'])
        unless status.success?
          raise ToolFailedError.new('RuboCop failed discovering targets.',
                                    instructions: stdout + stderr)
        end

        staged_set = lintable_paths.to_set
        # chomp, not strip: a leading or trailing space is part of the file name.
        stdout.each_line.map(&:chomp).select { |path| staged_set.include?(path) }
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

        Bundler.with_unbundled_env do
          Open3.capture3(BUNDLE_ENV.merge('BUNDLE_GEMFILE' => gemfile),
                         'bundle', 'exec', 'rubocop', *args, chdir: root)
        end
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
