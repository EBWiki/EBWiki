# frozen_string_literal: true

require 'json'

module Ebwiki
  module PreCommit
    class BrakemanBaseline
      BASELINE_PATH = 'config/brakeman.baseline.json'
      IGNORE_PATH = 'config/brakeman.ignore'

      def initialize(repo_root:)
        @repo_root = repo_root
      end

      def validate!
        approved_fingerprints
        ignored_fingerprints
        nil
      end

      def approved?(fingerprint)
        approved_fingerprints.include?(fingerprint) ||
          ignored_fingerprints.include?(fingerprint)
      end

      def reject_unapproved!(warnings, logger:)
        validate!
        unapproved = warnings.reject { |warning| approved?(warning.fingerprint) }
        return if unapproved.empty?

        body = unapproved.map { |warning| format_warning(warning) }.join("\n")
        logger.call(:error, body)
        raise ToolFailedError.new(
          'Brakeman reported unapproved warnings for the staged snapshot.',
          instructions: body
        )
      end

      private

      def format_warning(warning)
        "#{warning.file}:#{warning.line} #{warning.warning_type} " \
          "[#{warning.confidence_name}] #{warning.message} (#{warning.fingerprint})"
      end

      def approved_fingerprints
        @approved_fingerprints ||= parse_approved_fingerprints(load_json_object(BASELINE_PATH))
      end

      def ignored_fingerprints
        @ignored_fingerprints ||= parse_ignored_fingerprints(load_json_object(IGNORE_PATH))
      end

      def load_json_object(relative_path) # rubocop:disable Metrics/MethodLength
        reject_symlink_segments!(relative_path)
        path = File.join(@repo_root, relative_path)
        parsed = JSON.parse(File.read(path))
        return parsed if parsed.is_a?(Hash)

        raise UserFacingError.new(
          "Invalid #{relative_path}.",
          instructions: 'Expected a JSON object.'
        )
      rescue Errno::ENOENT
        raise UserFacingError.new(
          "Missing #{relative_path}.",
          instructions: "Add a valid #{relative_path} file to the repository."
        )
      rescue JSON::ParserError => e
        raise UserFacingError.new("Invalid #{relative_path}.", instructions: e.message)
      end

      def reject_symlink_segments!(relative_path)
        current = @repo_root
        relative_path.split('/').each do |segment|
          current = File.join(current, segment)
          next unless File.symlink?(current)

          raise UserFacingError.new(
            "Invalid #{relative_path}.",
            instructions: "#{relative_path} must be a regular file inside the snapshot."
          )
        end
      end

      def parse_approved_fingerprints(data)
        list = data['approved_fingerprints']
        unless list.is_a?(Array) && list.all?(String)
          raise UserFacingError.new(
            "Invalid #{BASELINE_PATH}.",
            instructions: 'approved_fingerprints must be a JSON array of strings.'
          )
        end

        list
      end

      def parse_ignored_fingerprints(data) # rubocop:disable Metrics/MethodLength
        list = data['ignored_warnings']
        valid = list.is_a?(Array) && list.all? do |entry|
          entry.is_a?(Hash) && entry['fingerprint'].is_a?(String)
        end
        unless valid
          raise UserFacingError.new(
            "Invalid #{IGNORE_PATH}.",
            instructions: 'ignored_warnings must be an array of objects with string fingerprints.'
          )
        end

        list.map { |entry| entry.fetch('fingerprint') }
      end
    end
  end
end
