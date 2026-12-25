# frozen_string_literal: true

module Ebwiki
  module PullRequest
    class StyleSecurityDisclosure
      SECTION_HEADING = '## Style/security rule changes'
      HEADING_PATTERN = %r{\A##[ \t]+Style/security rule changes[ \t]*\z}
      NEXT_HEADING_PATTERN = /\A##[ \t]+/
      FENCE_PATTERN = /\A[ \t]{0,3}(`{3,}|~{3,})/

      RULE_PATH_PATTERNS = %w[
        .rubocop.yml .rubocop.yaml .rubocop_todo.yml
        config/brakeman.yml config/brakeman.ignore config/brakeman.baseline.json
        Gemfile Gemfile.lock
      ].freeze

      # The files that decide what the hook and CI check, so changing one changes the rules.
      POLICY_PATHS = %w[
        config/pre_commit.yml bin/ebwiki-pre-commit script/install-pre-commit
        script/check_pr_style_security_disclosure.rb
        lib/ebwiki/pre_commit.rb lib/ebwiki/brakeman_gate.rb
        lib/ebwiki/pull_request/style_security_disclosure.rb
        lib/plugins/pre_commit/checks/static.rb
        .github/workflows/ci.yml .github/workflows/pr-style-security-disclosure.yml
      ].freeze
      POLICY_DIR = 'lib/ebwiki/pre_commit/'

      DEPENDENCY_PATHS = %w[Gemfile Gemfile.lock].freeze

      # A changed Gemfile or Gemfile.lock line that adds, removes or re-versions a rule tool:
      # RuboCop and its plugins, Brakeman, or the pre-commit gem. Diff headers never match.
      RULE_TOOL_DIFF_LINE = /^[+-](?![+-]{2})\s*(?:gem\s+['"])?(?:rubocop|brakeman|pre-commit)\b/
      BINARY_DIFF_LINE = /^Binary files .* differ$/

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

          rule_path?(path)
        end
      end

      private

      def rule_path?(path)
        RULE_PATH_PATTERNS.include?(path) || POLICY_PATHS.include?(path) ||
          path.start_with?(POLICY_DIR) || File.basename(path).start_with?('.rubocop')
      end

      def rule_tool_dependency_change?
        return true if @dependency_diff.nil?

        @dependency_diff.each_line.any? do |line|
          RULE_TOOL_DIFF_LINE.match?(line) || BINARY_DIFF_LINE.match?(line)
        end
      end

      def strip_html_comments(text)
        result = +''
        cursor = 0
        while (start_idx = text.index('<!--', cursor))
          result << text[cursor...start_idx]
          end_idx = text.index('-->', start_idx + 4)
          return result if end_idx.nil?

          cursor = end_idx + 3
        end
        result << text[cursor..]
      end

      def extract_section_lines
        state = { fence: nil, in_section: false, lines: [] }
        # Comments go first: GitHub hides them, so a heading inside one does not count.
        strip_html_comments(@body).each_line do |line|
          break if process_section_line(state, line) == :stop
        end
        state[:in_section] ? state[:lines] : nil
      end

      def process_section_line(state, line)
        stripped = line.chomp
        state[:fence] = update_fence_state(state[:fence], stripped)
        return (state[:lines] << line if state[:in_section]) && nil if state[:fence]

        if state[:in_section]
          return :stop if NEXT_HEADING_PATTERN.match?(stripped)

          state[:lines] << line
        elsif HEADING_PATTERN.match?(stripped)
          state[:in_section] = true
        end
      end

      def update_fence_state(current_fence, stripped)
        match = FENCE_PATTERN.match(stripped)
        return current_fence unless match

        marker = match[1]
        return marker if current_fence.nil?

        marker[0] == current_fence[0] && marker.length >= current_fence.length ? nil : current_fence
      end

      def disclosure_answer
        extract_section_lines.to_a.join.strip.split(/\n\s*\n/, 2).first.to_s.strip
      end
    end
  end
end
