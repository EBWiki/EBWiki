# frozen_string_literal: true

module Ebwiki
  module PreCommit
    class StagedChanges
      def initialize(repo_root:, git: GitCommand.new(repo_root: repo_root))
        @git = git
      end

      def entries
        @entries ||= @git.staged_name_status
      end

      def paths
        @paths ||= @git.staged_paths
      end

      def docs_only?
        return false if paths.empty?

        paths.all? { |path| docs_only_path?(path) }
      end

      def brakeman_needed?
        return false if paths.empty? || docs_only?

        paths.any? { |path| brakeman_trigger_path?(path) }
      end

      def rubocop_full_tree?
        paths.any? do |path|
          Ebwiki::PreCommit.rubocop_config_path?(path) ||
            LOCKFILE_PATHS.include?(path) ||
            RUBY_VERSION_PATHS.include?(path)
        end
      end

      def lintable_paths
        return [] if docs_only?

        entries.reject { |entry| entry[:status] == 'D' }
               .map { |entry| entry.fetch(:path) }
               .uniq
      end

      def skip_reason_for(check)
        return nil unless docs_only?

        "Only documentation paths are staged; skipping #{check}."
      end

      private

      def docs_only_path?(path)
        DOCS_ONLY_GLOBS.any? { |glob| File.fnmatch?(glob, path, File::FNM_PATHNAME | File::FNM_EXTGLOB) }
      end

      def brakeman_trigger_path?(path)
        BRAKEMAN_TRIGGER_GLOBS.any? do |glob|
          File.fnmatch?(glob, path, File::FNM_PATHNAME | File::FNM_EXTGLOB)
        end
      end
    end
  end
end
