#!/usr/bin/env ruby
# frozen_string_literal: true

require 'open3'

repo_root = File.expand_path('..', __dir__)
$LOAD_PATH.unshift(File.join(repo_root, 'lib'))
require 'ebwiki/pull_request/style_security_disclosure'

base_ref = ENV.fetch('PR_BASE_SHA', ENV.fetch('GITHUB_BASE_REF', 'origin/main'))
body = ENV.fetch('PR_BODY', '')

changed_raw, status = Open3.capture2('git', 'diff', '--name-status', '-z', "#{base_ref}...HEAD",
                                     chdir: repo_root)
unless status.success?
  warn "Could not diff against #{base_ref}"
  exit 1
end

files = []
tokens = changed_raw.split("\0").reject(&:empty?)
i = 0
while i < tokens.length
  code = tokens[i]
  i += 1
  if code.start_with?('R', 'C')
    files << tokens[i] << tokens[i + 1]
    i += 2
  else
    files << tokens[i]
    i += 1
  end
end
files = files.compact.reject(&:empty?).uniq

dependency_paths = Ebwiki::PullRequest::StyleSecurityDisclosure::DEPENDENCY_PATHS
dependency_diff, diff_status = Open3.capture2('git', 'diff', '--text', "#{base_ref}...HEAD", '--',
                                              *dependency_paths, chdir: repo_root)
unless diff_status.success?
  warn "Could not diff Gemfile and Gemfile.lock against #{base_ref}"
  exit 1
end

checker = Ebwiki::PullRequest::StyleSecurityDisclosure.new(body: body, changed_files: files,
                                                           dependency_diff: dependency_diff)

if checker.required? && !checker.satisfied?
  warn checker.failure_message
  exit 1
end

puts 'Style/security disclosure check passed.'
