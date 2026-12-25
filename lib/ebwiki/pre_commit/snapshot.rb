# frozen_string_literal: true

require 'fileutils'
require 'tmpdir'

module Ebwiki
  module PreCommit
    class Snapshot
      SYMLINK_MODE = '120000'
      EXECUTABLE_MODE = '100755'
      GITLINK_MODE = '160000'

      def initialize(repo_root:, git: GitCommand.new(repo_root: repo_root))
        @git = git
      end

      # Builds a directory tree matching the staged commit: HEAD plus staged index changes.
      def with_staged_app
        Dir.mktmpdir('ebwiki-pre-commit-') do |root|
          populate_from_head(root)
          apply_staged_overlays(root)
          yield root
        end
      end

      # Writes staged index entries under a temp tree (no working tree reads).
      # Yields only the paths that exist in the index, preserving file types and modes.
      def with_staged_files(paths)
        Dir.mktmpdir('ebwiki-rubocop-') do |root|
          written = paths.filter_map { |path| materialize_index_entry(root, path) }
          yield root, written
        end
      end

      private

      def populate_from_head(root)
        archive = @git.run!('archive', 'HEAD')
        IO.popen(['tar', '-x', '-C', root], 'wb') { |io| io.write(archive) }
      end

      def apply_staged_overlays(root)
        @git.staged_name_status.each { |entry| apply_staged_overlay(root, entry) }
      end

      def apply_staged_overlay(root, entry)
        case entry[:status][0]
        when 'D'
          remove_path(root, entry[:path])
        else
          remove_path(root, entry[:old_path]) if entry[:status][0] == 'R' && entry[:old_path]
          materialize_index_entry(root, entry[:path])
        end
      end

      def remove_path(root, relative_path)
        target = safe_target_path(root, relative_path)
        FileUtils.rm_rf(target) if File.symlink?(target) || File.exist?(target)
      end

      def materialize_index_entry(root, relative_path)
        entry = @git.index_entry(relative_path)
        return nil if entry.nil? || entry[:mode] == GITLINK_MODE

        content = @git.blob_at_index(relative_path)
        return nil if content.nil?

        target = prepare_target(root, relative_path)
        write_entry(target, entry[:mode], content)
        target
      end

      def prepare_target(root, relative_path)
        ensure_real_ancestors(root, relative_path)
        target = safe_target_path(root, relative_path)
        unlink_existing(target)
        target
      end

      def ensure_real_ancestors(root, relative_path)
        parts = relative_path.split('/')[0...-1]
        current = root
        parts.each do |segment|
          current = File.join(current, segment)
          File.unlink(current) if File.symlink?(current)
          Dir.mkdir(current) unless File.directory?(current)
        end
      end

      def safe_target_path(root, relative_path)
        expanded_root = File.expand_path(root)
        target = File.expand_path(relative_path, expanded_root)
        unless target == expanded_root || target.start_with?("#{expanded_root}/")
          raise UserFacingError,
                "Refusing to materialize path outside snapshot: #{relative_path}"
        end

        target
      end

      def unlink_existing(target)
        if File.symlink?(target) || File.file?(target)
          File.unlink(target)
        elsif File.directory?(target)
          FileUtils.rm_rf(target)
        end
      end

      def write_entry(target, mode, content)
        if mode == SYMLINK_MODE
          File.symlink(content, target)
        else
          File.binwrite(target, content)
          File.chmod(0o755, target) if mode == EXECUTABLE_MODE
        end
      end
    end
  end
end
