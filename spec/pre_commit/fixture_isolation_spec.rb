# frozen_string_literal: true

require_relative '../pre_commit_spec_helper'

RSpec.describe PreCommitGitRepo do
  it 'ignores an inherited GIT_DIR so fixtures never touch another repository' do
    previous = ENV.fetch('GIT_DIR', nil)
    ENV['GIT_DIR'] = '/nonexistent/other-repository'
    with_pre_commit_repo do |root|
      expect(capture_git(root, 'rev-parse', '--git-dir').strip).to eq('.git')
    end
    expect(ENV.fetch('GIT_DIR')).to eq('/nonexistent/other-repository')
  ensure
    ENV['GIT_DIR'] = previous
  end
end
