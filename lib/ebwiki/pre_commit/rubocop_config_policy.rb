# frozen_string_literal: true

require 'pathname'
require 'yaml'
require_relative 'rubocop_config_resolver'

module Ebwiki
  module PreCommit
    # Only static in-repository RuboCop settings are supported by the staged checker.
    class RubocopConfigPolicy
      def initialize(root)
        @root = root
      end

      def validate!
        verify_file!('.rubocop.yml')
        reject_options_file!
        queue = Dir.glob('**/.rubocop*.{yml,yaml}', File::FNM_DOTMATCH, base: @root)
        seen = []
        until queue.empty?
          path = queue.shift
          next if seen.include?(path)

          seen << path
          queue.concat(inherited_paths(path))
        end
      end

      private

      def reject_options_file!
        path = absolute('.rubocop')
        return unless File.exist?(path) || File.symlink?(path)

        raise ToolFailedError, 'RuboCop option files are unsupported; use .rubocop.yml.'
      end

      def inherited_paths(path) # rubocop:disable Metrics/MethodLength
        verify_file!(path)
        raw = File.read(absolute(path))
        reject_dynamic_config!(raw, path)
        parsed = YAML.safe_load(raw, permitted_classes: [Regexp, Symbol], aliases: true)
        return [] if parsed.nil?
        raise ToolFailedError, "Invalid RuboCop config: #{path}." unless parsed.is_a?(Hash)

        reject_external_settings!(parsed, path)
        Array(parsed['inherit_from']).flat_map { |entry| local_matches(path, entry) }
      rescue Psych::Exception => e
        raise ToolFailedError.new("Invalid RuboCop configuration: #{path}.",
                                  instructions: e.message)
      end

      def reject_dynamic_config!(raw, path)
        return unless raw.include?('<%')

        raise ToolFailedError, "Dynamic RuboCop configuration is unsupported: #{path}."
      end

      def reject_external_settings!(parsed, path)
        plugins = Array(parsed['plugins'])
        return if !parsed['inherit_gem'] && !parsed['require'] && supported_plugins?(plugins)

        raise ToolFailedError,
              "External RuboCop settings or custom require is unsupported: #{path}."
      end

      def supported_plugins?(plugins)
        plugins.all? { |plugin| plugin.is_a?(String) && plugin.match?(/\Arubocop-[a-z0-9_-]+\z/) }
      end

      def local_matches(config, entry)
        pattern = local_pattern(config, entry)
        reject_symlink_prefix!(pattern, glob: true)
        matches = Dir.glob(pattern, File::FNM_DOTMATCH, base: @root)
        matches = [pattern] if matches.empty? && !RubocopConfigResolver::GLOB_META.match?(pattern)
        matches.each { |path| verify_file!(path) }
        matches
      end

      def local_pattern(config, entry)
        unless entry.is_a?(String) && !entry.empty? && !entry.start_with?('/', '~') &&
               !entry.match?(/\A[a-z][a-z0-9+.-]*:/i)
          raise ToolFailedError,
                "RuboCop inherit_from must name files inside the repository: #{config}."
        end
        pattern = Pathname.new(File.join(File.dirname(config), entry)).cleanpath.to_s
        verify_relative!(pattern)
        pattern
      end

      def verify_file!(path)
        verify_relative!(path)
        reject_symlink_prefix!(path)
        return if File.file?(absolute(path))

        raise ToolFailedError,
              "RuboCop settings must be regular files inside the repository: #{path}."
      end

      def reject_symlink_prefix!(path, glob: false)
        current = @root
        path.split('/').each do |part|
          break if glob && RubocopConfigResolver::GLOB_META.match?(part)

          current = File.join(current, part)
          next unless File.symlink?(current)

          raise ToolFailedError, "RuboCop settings must not be symbolic links: #{path}."
        end
      end

      def verify_relative!(path)
        return unless path.start_with?('/', '../') || path == '..'

        raise ToolFailedError, "RuboCop settings must remain inside the repository: #{path}."
      end

      def absolute(path)
        File.join(@root, path)
      end
    end
  end
end
