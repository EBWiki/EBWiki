# frozen_string_literal: true

module Ebwiki
  module PullRequest
    class StyleSecurityDisclosure
      SECTION_HEADING = '## Style/security rule changes'
      HEADING_PATTERN = %r{\A##[ \t]+Style/security rule changes[ \t]*\z}
      NEXT_HEADING_PATTERN = /\A##[ \t]+/
      FENCE_PATTERN = /\A[ \t]{0,3}(`{3,}|~{3,})/
      HTML_COMMENT_PATTERN = /<!--.*?-->/m

      RULE_PATH_PATTERNS = [
        '.rubocop.yml',
        '.rubocop.yaml',
        '.rubocop_todo.yml',
        'config/brakeman.yml',
        'config/brakeman.ignore',
        'config/brakeman.baseline.json',
        'Gemfile',
        'Gemfile.lock'
      ].freeze

      DEPENDENCY_PATHS = %w[Gemfile Gemfile.lock].freeze

      # A changed Gemfile or Gemfile.lock line that adds, removes or re-versions a rule tool:
      # RuboCop and its plugins, Brakeman, or the pre-commit gem. Diff headers never match.
      RULE_TOOL_DIFF_LINE = /^[+-](?![+-]{2})\s*(?:gem\s+['"])?(?:rubocop|brakeman|pre-commit)\b/
      BINARY_DIFF_LINE = /^Binary files .* differ$/

      # dependency_diff is the unified diff of Gemfile and Gemfile.lock for this pull request.
      # When it is nil, any change to those files counts as a rule change.
      def initialize(body:, changed_files:, dependency_diff: nil)
        @body = body.to_s
        @changed_files = changed_files
        @dependency_diff = dependency_diff
      end

      def required?
        rule_related_changes.any?
      end

      def satisfied?
        return true unless required?

        normalized = disclosure_answer.to_s.strip
        !normalized.empty? && normalized.casecmp('none') != 0
      end

      def failure_message
        return nil if satisfied?

        files = rule_related_changes.join(', ')
        <<~MSG.strip
          #{SECTION_HEADING} is required because this pull request touches #{files}.
          Fill in the section with the exact cop or check, before and after, why, affected paths,
          exclusion or baseline updates, and how you verified the change. Write None only when no
          rule files changed.
        MSG
      end

      def rule_related_changes
        @rule_related_changes ||= @changed_files.select do |path|
          next rule_tool_dependency_change? if DEPENDENCY_PATHS.include?(path)

          RULE_PATH_PATTERNS.include?(path) || File.basename(path).start_with?('.rubocop')
        end
      end

      private

      def rule_tool_dependency_change?
        return true if @dependency_diff.nil?

        @dependency_diff.each_line.any? do |line|
          RULE_TOOL_DIFF_LINE.match?(line) || BINARY_DIFF_LINE.match?(line)
        end
      end

      def section_content
        lines = extract_section_lines
        return nil if lines.nil?

        lines.join.gsub(HTML_COMMENT_PATTERN, '').strip
      end

      def extract_section_lines
        state = { fence: nil, in_section: false, lines: [] }
        @body.each_line do |line|
          break if process_section_line(state, line) == :stop
        end
        state[:in_section] ? state[:lines] : nil
      end

      def process_section_line(state, line)
        stripped = line.chomp
        state[:fence] = update_fence_state(state[:fence], stripped)
        return record_fenced_line(state, line) if state[:fence]

        if state[:in_section]
          return :stop if NEXT_HEADING_PATTERN.match?(stripped)

          state[:lines] << line
        elsif HEADING_PATTERN.match?(stripped)
          state[:in_section] = true
        end
      end

      def record_fenced_line(state, line)
        state[:lines] << line if state[:in_section]
        nil
      end

      def update_fence_state(current_fence, stripped)
        match = FENCE_PATTERN.match(stripped)
        return current_fence unless match

        marker = match[1]
        return marker if current_fence.nil?

        marker[0] == current_fence[0] && marker.length >= current_fence.length ? nil : current_fence
      end

      def disclosure_answer
        content = section_content
        return nil if content.nil?

        content.split(/\n\s*\n/, 2).first.to_s.strip
      end
    end
  end
end
