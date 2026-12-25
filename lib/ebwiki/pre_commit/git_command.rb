# frozen_string_literal: true

require 'open3'

module Ebwiki
  module PreCommit
    class GitCommand
      def initialize(repo_root:)
        @repo_root = repo_root
      end

      def run!(*args)
        stdout, stderr, status = Open3.capture3(
          { 'GIT_TERMINAL_PROMPT' => '0' },
          'git', *args,
          chdir: @repo_root
        )
        return stdout if status.success?

        raise ToolFailedError.new(
          "git #{args.join(' ')} failed (exit #{status.exitstatus})",
          instructions: stderr.empty? ? stdout : stderr
        )
      end

      def staged_name_status
        out = run!('diff', '--cached', '--name-status', '-z')
        parse_name_status_z(out)
      end

      def staged_paths
        staged_name_status.flat_map { |entry| [entry[:old_path], entry[:path]].compact }.uniq
      end

      def index_entry(path)
        out = run!('ls-files', '--stage', '-z', '--', path)
        record = out.split("\0").reject(&:empty?).first
        return nil unless record

        meta = record.split("\t", 2).first
        mode, sha, stage = meta.split(' ', 3)
        { mode: mode, sha: sha, stage: stage }
      end

      def index_paths
        run!('ls-files', '-z').split("\0").reject(&:empty?)
      end

      def blob_at_index(path)
        run!('show', ":#{path}")
      rescue ToolFailedError
        nil
      end

      private

      def parse_name_status_z(data)
        entries = []
        tokens = data.split("\0").reject(&:empty?)
        i = 0
        while i < tokens.length
          status = tokens[i]
          i += 1
          if status.start_with?('R', 'C')
            entries << { status: status, path: tokens[i + 1], old_path: tokens[i] }
            i += 2
          else
            entries << { status: status, path: tokens[i] }
            i += 1
          end
        end
        entries
      end
    end
  end
end
