# frozen_string_literal: true

require 'pathname'
require 'yaml'

module Ebwiki
  module PreCommit
    # Resolves every RuboCop config file reached through inherit_from, including globs.
    module RubocopConfigResolver
      GLOB_META = /[*?\[\]{}]/
      GLOB_FLAGS = File::FNM_PATHNAME | File::FNM_EXTGLOB | File::FNM_DOTMATCH

      module_function

      def inherited_paths(root)
        walk(root).first
      end

      def inherited_globs(root)
        walk(root).last
      end

      # True when a changed path is an inherited config. Glob patterns are matched too, because a
      # deleted or renamed file is no longer in the tree.
      def inherited_change?(root, changed_paths)
        files, globs = walk(root)
        changed_paths.any? { |path| files.include?(path) || glob_match?(globs, path) }
      end

      def glob_match?(globs, path)
        globs.any? { |glob| File.fnmatch?(glob, path, GLOB_FLAGS) }
      end

      # Returns the inherited files that exist and the glob patterns that lead to them.
      def walk(root) # rubocop:disable Metrics/MethodLength
        queue = Dir.glob('**/.rubocop*', File::FNM_DOTMATCH, base: root).select do |rel|
          File.file?(File.join(root, rel))
        end
        files = []
        globs = []
        until queue.empty?
          inherit_from_patterns(root, queue.shift).each do |pattern|
            globs |= [pattern] if GLOB_META.match?(pattern)
            (expand_pattern(root, pattern) - files).each do |path|
              files << path
              queue << path
            end
          end
        end
        [files, globs]
      end

      def inherit_from_patterns(root, config_path)
        file = File.join(root, config_path)
        return [] unless File.file?(file)

        parsed = YAML.safe_load_file(file, permitted_classes: [Regexp, Symbol], aliases: true)
        return [] unless parsed.is_a?(Hash)

        entries = Array(parsed['inherit_from']).grep(String).grep_v(%r{\Ahttps?://})
        entries.filter_map { |entry| repo_pattern(config_path, entry) }
      rescue Psych::Exception
        [] # RuboCop loads the same file next and reports what is wrong with it.
      end

      # The entry as a path from the repository root, or nil when it points outside.
      def repo_pattern(config_path, entry)
        pattern = Pathname.new(File.join(File.dirname(config_path), entry)).cleanpath.to_s
        pattern unless pattern.start_with?('/', '../') || pattern == '..'
      end

      def expand_pattern(root, pattern)
        matches = Dir.glob(pattern, File::FNM_DOTMATCH, base: root).filter_map do |match|
          next unless File.file?(File.join(root, match))

          Pathname.new(match).cleanpath.to_s
        end
        return matches unless matches.empty?

        GLOB_META.match?(pattern) ? [] : [pattern]
      end
    end
  end
end
