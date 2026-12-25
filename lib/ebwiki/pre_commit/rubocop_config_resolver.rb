# frozen_string_literal: true

require 'pathname'
require 'yaml'

module Ebwiki
  module PreCommit
    # Resolves every RuboCop config file reached through inherit_from, including globs.
    module RubocopConfigResolver
      GLOB_META = /[*?\[\]{}]/

      module_function

      def inherited_paths(root)
        queue = Dir.glob('**/.rubocop*', File::FNM_DOTMATCH, base: root).select do |rel|
          File.file?(File.join(root, rel))
        end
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

        Array(parsed['inherit_from']).grep(String).grep_v(%r{\Ahttps?://}).flat_map do |entry|
          expand_entry(root, config_path, entry)
        end.uniq
      rescue Psych::Exception
        [] # RuboCop loads the same file next and reports what is wrong with it.
      end

      def expand_entry(root, config_path, entry)
        pattern = Pathname.new(File.join(File.dirname(config_path), entry)).cleanpath.to_s
        return [] if pattern.start_with?('/', '../') || pattern == '..'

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
