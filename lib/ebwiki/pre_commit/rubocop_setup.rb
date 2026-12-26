# frozen_string_literal: true

require_relative 'rubocop_config_policy'
require_relative 'rubocop_toolchain'

module Ebwiki
  module PreCommit
    # Validates staged RuboCop configuration and toolchain before launching the scanner.
    class RubocopSetup
      def initialize(root)
        @root = root
      end

      def validate!(staged:)
        RubocopConfigPolicy.new(@root).validate!
        validate_versions! if bundle_required?(staged)
      end

      private

      def bundle_required?(staged)
        %w[Gemfile Gemfile.lock].any? do |name|
          File.exist?(absolute(name)) || File.symlink?(absolute(name)) ||
            staged.paths.include?(name)
        end
      end

      def validate_versions!
        %w[Gemfile Gemfile.lock].each do |name|
          path = absolute(name)
          next if File.file?(path) && !File.symlink?(path)

          raise ToolFailedError, "Stage a regular #{name} file before running RuboCop."
        end
        RubocopToolchain.new(absolute('Gemfile.lock')).validate!
      end

      def absolute(path)
        File.join(@root, path)
      end
    end
  end
end
