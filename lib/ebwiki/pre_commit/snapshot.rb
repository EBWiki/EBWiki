# frozen_string_literal: true

require 'tmpdir'

module Ebwiki
  module PreCommit
    # A throwaway directory holding what the index would commit. Git writes it, so deletions,
    # renames, links, file modes and folder/link swaps need no handling here, nothing is written
    # or removed outside the directory, and a file Git cannot read stops the check.
    class Snapshot
      def initialize(repo_root:, git: GitCommand.new(repo_root: repo_root))
        @git = git
      end

      def with_staged_app
        refuse_unmerged_entries
        Dir.mktmpdir('ebwiki-pre-commit-') do |root|
          checkout_index(root)
          yield root
        end
      end

      private

      def checkout_index(root)
        @git.run!('-c', 'core.autocrlf=false', '-c', 'core.eol=lf',
                  'checkout-index', '--all', '--ignore-skip-worktree-bits', "--prefix=#{root}/")
      end

      def refuse_unmerged_entries
        return if @git.run!('ls-files', '--unmerged', '-z').empty?

        raise ToolFailedError, 'Resolve the merge conflicts in the index before committing.'
      end
    end
  end
end
