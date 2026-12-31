# frozen_string_literal: true

require 'bundler'

module Ebwiki
  module PreCommit
    # Validates loaded tool and transitive runtime dependency versions against the staged lockfile.
    class RubocopToolchain
      def initialize(lockfile)
        @specs = Bundler::LockfileParser.new(File.read(lockfile)).specs.group_by(&:name)
      end

      def validate!
        roots = %w[rubocop pre-commit] + @specs.keys.grep(/\Arubocop-/)
        validate_dependencies!(roots)
      end

      private

      def validate_dependencies!(names)
        visited = []
        until names.empty?
          name = names.shift
          next if visited.include?(name)

          visited << name
          matched = matching_spec(name)
          names.concat(matched.dependencies.map(&:name))
        end
      end

      def matching_spec(name)
        loaded = Gem.loaded_specs[name]
        matched = @specs.fetch(name, []).find { |spec| loaded && spec.version == loaded.version }
        return matched if matched

        raise ToolFailedError,
              "RuboCop toolchain differs for #{name}. Run bundle install with staged Gemfile.lock."
      end
    end
  end
end
