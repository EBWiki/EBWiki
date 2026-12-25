# frozen_string_literal: true

require 'bundler'
require 'open3'
require 'yaml'

module Ebwiki
  module PreCommit
    class RubocopRunner
      def initialize(repo_root:, git: GitCommand.new(repo_root: repo_root))
        @repo_root = repo_root
        @git = git
      end

      def run(staged:, logger: ->(*) {})
        return skip(logger, staged.skip_reason_for('RuboCop')) if staged.skip_reason_for('RuboCop')

        require 'rubocop'
        staged.rubocop_full_tree? ? run_full_tree(logger) : run_staged_files(logger, staged)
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

      def run_full_tree(logger)
        Snapshot.new(repo_root: @repo_root, git: @git).with_staged_app do |root|
          output, success = execute_rubocop(root, ['--format', 'simple', '--force-exclusion'])
          report_result(logger, 'full tree', success, output)
        end
      end

      def run_staged_files(logger, staged)
        lintable_paths = staged.lintable_paths
        return skip(logger, 'No RuboCop-eligible Ruby paths staged.') if lintable_paths.empty?

        to_materialize = (lintable_paths + staged_support_paths).uniq
        Snapshot.new(repo_root: @repo_root,
                     git: @git).with_staged_files(to_materialize) do |root, _|
          targets = discover_staged_targets(root, lintable_paths)
          return skip(logger, 'No RuboCop-eligible Ruby paths staged.') if targets.empty?

          args = ['--format', 'simple', '--force-exclusion', '--'] + targets
          output, success = execute_rubocop(root, args)
          report_result(logger, "#{targets.size} staged file(s)", success, output)
        end
      end

      def staged_support_paths
        config_paths = @git.index_paths.select { |path| Ebwiki::PreCommit.rubocop_config_path?(path) }
        inherited = config_paths.flat_map { |path| extract_inherit_from(path) }.uniq
        (config_paths + inherited + LOCKFILE_PATHS + RUBY_VERSION_PATHS).uniq
      end

      def extract_inherit_from(config_path)
        parsed = parse_staged_yaml(config_path)
        return [] unless parsed.is_a?(Hash)

        base_dir = File.dirname(config_path)
        Array(parsed['inherit_from']).filter_map { |entry| resolve_inherited(base_dir, entry) }
      end

      def parse_staged_yaml(config_path)
        raw = @git.blob_at_index(config_path)
        raw.nil? ? nil : YAML.safe_load(raw, aliases: true)
      rescue Psych::SyntaxError
        nil
      end

      def resolve_inherited(base_dir, entry)
        return nil unless entry.is_a?(String) && !entry.match?(%r{\Ahttps?://})

        (base_dir == '.' ? entry : File.join(base_dir, entry)).delete_prefix('./')
      end

      def discover_staged_targets(root, lintable_paths)
        stdout, stderr, status = capture_rubocop(root, ['--list-target-files'])
        unless status.success?
          raise ToolFailedError.new('RuboCop failed discovering targets.',
                                    instructions: stdout + stderr)
        end

        staged_set = lintable_paths.to_set
        stdout.each_line.map(&:strip).select { |path| staged_set.include?(path) }
      end

      def execute_rubocop(root, args)
        stdout, stderr, status = capture_rubocop(root, args)
        [stdout + stderr, status.success?]
      end

      def capture_rubocop(root, args)
        gemfile = File.join(root, 'Gemfile')
        unless File.file?(gemfile)
          return Open3.capture3('bundle', 'exec', 'rubocop', *args,
                                chdir: root)
        end

        Bundler.with_unbundled_env do
          Open3.capture3({ 'BUNDLE_GEMFILE' => gemfile }, 'bundle', 'exec', 'rubocop', *args,
                         chdir: root)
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
