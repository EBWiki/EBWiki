# frozen_string_literal: true

require_relative '../pre_commit/rubocop_config_resolver'

module Ebwiki
  module PullRequest
    # Tracks CommonMark fenced code block open/close transitions.
    module MarkdownFence
      OPEN_PATTERN = /\A[ \t]{0,3}(`{3,}|~{3,})(.*)\z/
      CLOSE_PATTERN = /\A[ \t]{0,3}(`{3,}|~{3,})[ \t]*\z/

      module_function

      def update(current_fence, stripped)
        return open_marker(stripped) if current_fence.nil?

        closing?(current_fence, stripped) ? nil : current_fence
      end

      def open_marker(stripped)
        match = OPEN_PATTERN.match(stripped)
        return nil unless match

        marker = match[1]
        return nil if marker.start_with?('`') && match[2].include?('`')

        marker
      end

      def closing?(current_fence, stripped)
        match = CLOSE_PATTERN.match(stripped)
        return false unless match

        marker = match[1]
        marker[0] == current_fence[0] && marker.length >= current_fence.length
      end
    end

    # Strips HTML comments outside fenced code blocks and inline code spans, then extracts
    # the first paragraph under the Style/security rule changes heading.
    class MarkdownDisclosureParser
      HEADING_PATTERN = %r{\A##[ \t]+Style/security rule changes[ \t]*\z}
      NEXT_HEADING_PATTERN = /\A##[ \t]+/

      def self.extract_answer(body)
        new(body.to_s).extract_answer
      end

      def initialize(body)
        @body = body
      end

      def extract_answer
        extract_section_lines.to_a.join.strip.split(/\n\s*\n/, 2).first.to_s.strip
      end

      private

      def extract_section_lines
        state = { fence: nil, in_section: false, lines: [] }
        strip_html_comments(@body).each_line do |line|
          break if process_section_line(state, line) == :stop
        end
        state[:in_section] ? state[:lines] : nil
      end

      def process_section_line(state, line)
        stripped = line.chomp
        state[:fence] = MarkdownFence.update(state[:fence], stripped)
        return (state[:lines] << line if state[:in_section]) && nil if state[:fence]

        if state[:in_section]
          return :stop if NEXT_HEADING_PATTERN.match?(stripped)

          state[:lines] << line
        elsif HEADING_PATTERN.match?(stripped)
          state[:in_section] = true
        end
      end

      def strip_html_comments(text)
        state = { fence: nil, in_comment: false, out: +'' }
        text.each_line { |line| strip_comments_in_line(state, line) }
        state[:out]
      end

      def strip_comments_in_line(state, line) # rubocop:disable Metrics/MethodLength
        if state[:fence]
          state[:out] << line
          state[:fence] = MarkdownFence.update(state[:fence], line.chomp)
          return
        end
        if !state[:in_comment] && (opened = MarkdownFence.open_marker(line.chomp))
          state[:fence] = opened
          state[:out] << line
          return
        end
        scan_inline_comments(state, line)
      end

      def scan_inline_comments(state, line)
        i = 0
        i = advance_inline_scan(state, line, i) while i && i < line.length
      end

      def advance_inline_scan(state, line, idx)
        return close_comment(state, line, idx) if state[:in_comment]
        return copy_code_span(state[:out], line, idx) if line[idx] == '`'

        if line[idx, 4] == '<!--'
          state[:in_comment] = true
          return idx + 4
        end

        state[:out] << line[idx]
        idx + 1
      end

      def close_comment(state, line, idx)
        end_idx = line.index('-->', idx)
        return nil if end_idx.nil?

        state[:in_comment] = false
        end_idx + 3
      end

      def copy_code_span(out, line, start_idx)
        tick_end = count_ticks(line, start_idx)
        count = tick_end - start_idx
        close_idx = find_matching_ticks(line, tick_end, count)
        span_end = close_idx ? close_idx + count : tick_end
        out << line[start_idx...span_end]
        span_end
      end

      def find_matching_ticks(line, pos, count) # rubocop:disable Metrics/MethodLength
        i = pos
        while i < line.length
          if line[i] == '`'
            run_end = count_ticks(line, i)
            return i if (run_end - i) == count

            i = run_end
          else
            i += 1
          end
        end
        nil
      end

      def count_ticks(line, pos)
        pos += 1 while pos < line.length && line[pos] == '`'
        pos
      end
    end

    class StyleSecurityDisclosure
      SECTION_HEADING = '## Style/security rule changes'

      RULE_PATH_PATTERNS = %w[
        .rubocop.yml .rubocop.yaml .rubocop_todo.yml
        config/brakeman.yml config/brakeman.ignore config/brakeman.baseline.json
        Gemfile Gemfile.lock .ruby-version
      ].freeze

      # The files that decide what the hook and CI check, so changing one changes the rules.
      POLICY_PATHS = %w[
        config/pre_commit.yml bin/ebwiki-pre-commit script/install-pre-commit
        script/check_pr_style_security_disclosure.rb
        lib/ebwiki/pre_commit.rb lib/ebwiki/brakeman_gate.rb
        lib/ebwiki/pull_request/style_security_disclosure.rb
        lib/plugins/pre_commit/checks/static.rb
        .github/workflows/ci.yml .github/workflows/pr-style-security-disclosure.yml
        Rakefile
      ].freeze
      POLICY_DIR = 'lib/ebwiki/pre_commit/'

      DEPENDENCY_PATHS = %w[Gemfile Gemfile.lock].freeze

      # A changed Gemfile or Gemfile.lock line that adds, removes or re-versions a rule tool:
      # RuboCop and its plugins, Brakeman, or the pre-commit gem. Diff headers never match.
      RULE_TOOL_DIFF_LINE = /^[+-](?![+-]{2})\s*(?:gem\s+['"])?(?:rubocop|brakeman|pre-commit)\b/
      BINARY_DIFF_LINE = /^Binary files .* differ$/

      def initialize(body:, changed_files:, dependency_diff: nil, repo_root: nil,
                     inherited_rubocop_paths: nil)
        @body = body.to_s
        @changed_files = changed_files
        @dependency_diff = dependency_diff
        @inherited_rubocop_paths = resolve_inherited_paths(repo_root, inherited_rubocop_paths)
        @inherited_rubocop_globs = resolve_inherited_globs(repo_root, inherited_rubocop_paths)
      end

      def required?
        rule_related_changes.any?
      end

      def satisfied?
        return true unless required?

        # Letters and digits only, so "None." or "**None**" still counts as None.
        words = MarkdownDisclosureParser.extract_answer(@body).gsub(/[^[:alnum:]]/, '')
        !words.empty? && !words.casecmp?('none')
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

      def resolve_inherited_paths(repo_root, explicit_paths)
        return explicit_paths.to_a unless explicit_paths.nil?
        return [] if repo_root.nil?

        Ebwiki::PreCommit::RubocopConfigResolver.inherited_paths(repo_root)
      end

      def resolve_inherited_globs(repo_root, explicit_paths)
        return [] unless explicit_paths.nil? && repo_root

        Ebwiki::PreCommit::RubocopConfigResolver.inherited_globs(repo_root)
      end

      def rule_path?(path)
        RULE_PATH_PATTERNS.include?(path) || POLICY_PATHS.include?(path) ||
          path.start_with?(POLICY_DIR) || File.basename(path).start_with?('.rubocop') ||
          inherited_rubocop_path?(path)
      end

      # A glob also covers a rule file this pull request deletes.
      def inherited_rubocop_path?(path)
        @inherited_rubocop_paths.include?(path) ||
          Ebwiki::PreCommit::RubocopConfigResolver.glob_match?(@inherited_rubocop_globs, path)
      end

      def rule_tool_dependency_change?
        return true if @dependency_diff.nil?

        @dependency_diff.each_line.any? do |line|
          RULE_TOOL_DIFF_LINE.match?(line) || BINARY_DIFF_LINE.match?(line)
        end
      end
    end
  end
end
