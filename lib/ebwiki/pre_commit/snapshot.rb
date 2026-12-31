# frozen_string_literal: true

require 'fileutils'
require 'open3'
require 'tmpdir'

module Ebwiki
  module PreCommit
    # A throwaway directory holding the exact raw bytes staged in the Git index.
    # Reading blobs via `git cat-file --batch` avoids `.gitattributes`, EOL, and smudge conversions
    # while preserving file modes and isolation inside the temporary directory.
    # Staged symbolic links are refused: one can point outside the copy, or at a pipe that never
    # finishes reading.
    class Snapshot
      SYMLINK_MODE = '120000'
      EXECUTABLE_MODE = '100755'
      GITLINK_MODE = '160000'

      def initialize(repo_root:, git: GitCommand.new(repo_root: repo_root))
        @repo_root = repo_root
        @git = git
      end

      def with_staged_app
        refuse_unmerged_entries
        Dir.mktmpdir('ebwiki-pre-commit-') do |root|
          materialize_index(root)
          yield root
        end
      end

      private

      def materialize_index(root)
        entries = index_entries
        refuse_symlink_entries(entries)
        gitlinks, blob_entries = entries.partition { |entry| entry[:mode] == GITLINK_MODE }
        gitlinks.each { |entry| FileUtils.mkdir_p(safe_dest_path(root, entry[:path])) }
        return if blob_entries.empty?

        stream_blobs(blob_entries) { |entry, content| write_entry(root, entry, content) }
      end

      def index_entries
        raw = @git.run!('ls-files', '--stage', '-z')
        raw.split("\0").reject(&:empty?).map do |record|
          meta, path = record.split("\t", 2)
          mode, oid, _stage = meta.split(' ', 3)
          { mode: mode, oid: oid, path: path }
        end
      end

      def stream_blobs(entries, &)
        Open3.popen3({ 'GIT_TERMINAL_PROMPT' => '0' }, 'git', 'cat-file', '--batch',
                     chdir: @repo_root) do |stdin, stdout, stderr, wait_thr|
          read_error = pump_batch_stream(stdin, stdout, entries, &)
          err_output = stderr.read
          raise read_error if read_error
          next if wait_thr.value.success?

          raise ToolFailedError.new('git cat-file --batch failed while building staged snapshot.',
                                    instructions: err_output)
        end
      end

      def pump_batch_stream(stdin, stdout, entries)
        stdin.binmode
        stdout.binmode
        writer = Thread.new { write_oids(stdin, entries) }
        entries.each { |entry| yield entry, read_blob(stdout, entry) }
        nil
      rescue StandardError => e
        e
      ensure
        # Closing our end first stops git after a failed read. Otherwise git waits for us to read,
        # the writer waits for git to read, and the commit hangs.
        stdout.close
        writer&.join
      end

      def write_oids(stdin, entries)
        entries.each { |entry| stdin.write("#{entry[:oid]}\n") }
        stdin.close
      rescue IOError, Errno::EPIPE
        nil # git stopped reading; the reading side reports why.
      end

      def read_blob(stdout, entry)
        size = parse_blob_size(stdout.gets("\n"), entry[:path])
        content = size.zero? ? +'' : stdout.read(size)
        return content if content && content.bytesize == size && stdout.read(1) == "\n"

        raise ToolFailedError, "Truncated staged blob for #{entry[:path]}."
      end

      def parse_blob_size(header, path)
        raise ToolFailedError, "Unexpected end of git cat-file output for #{path}." if header.nil?

        _oid, type, size_str = header.chomp.split(' ', 3)
        return Integer(size_str, 10) if type == 'blob' && size_str

        raise ToolFailedError, "Could not read staged blob for #{path} (#{header.chomp})."
      end

      def write_entry(root, entry, content)
        dest = safe_dest_path(root, entry[:path])
        FileUtils.mkdir_p(File.dirname(dest))
        File.binwrite(dest, content)
        File.chmod(0o755, dest) if entry[:mode] == EXECUTABLE_MODE
      end

      def safe_dest_path(root, rel_path)
        str = rel_path.to_s
        if unsafe_path?(str)
          raise ToolFailedError,
                "Refusing unsafe staged path: #{rel_path.inspect}"
        end

        File.join(root, str)
      end

      def unsafe_path?(str)
        str.empty? || str.start_with?('/') ||
          str.split('/', -1).any? { |seg| seg.empty? || seg == '.' || seg == '..' }
      end

      def refuse_symlink_entries(entries)
        path = entries.find { |entry| entry[:mode] == SYMLINK_MODE }&.fetch(:path)
        return unless path

        raise ToolFailedError, "Staged files must not be symbolic links: #{path.inspect}. " \
                               'Replace it with an ordinary file, stage it, and commit again.'
      end

      def refuse_unmerged_entries
        return if @git.run!('ls-files', '--unmerged', '-z').empty?

        raise ToolFailedError, 'Resolve the merge conflicts in the index before committing.'
      end
    end
  end
end
