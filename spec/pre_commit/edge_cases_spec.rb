# frozen_string_literal: true

require 'open3'
require_relative '../pre_commit_spec_helper'

RSpec.describe Ebwiki::PreCommit::Runner do
  let(:messages) { [] }
  let(:logger) { ->(level, message) { messages << [level, message] } }

  def run_static(root)
    described_class.new(repo_root: root, logger: logger).call
  end

  def commit_all(root, message)
    run_git(root, 'add', '-A')
    run_git(root, 'commit', '-q', '-m', message)
  end

  def git_state(root)
    status, = Open3.capture2('git', 'status', '--porcelain=v1', '-z', '--untracked-files=all',
                             chdir: root)
    unstaged, = Open3.capture2('git', 'diff', '--binary', chdir: root)
    staged, = Open3.capture2('git', 'diff', '--cached', '--binary', chdir: root)
    [status, unstaged, staged]
  end

  clean_ruby = "# frozen_string_literal: true\n\nmodule Clean\n  VERSION = '1'\nend\n"

  it 'passes and says so when nothing is staged' do
    with_pre_commit_repo do |root|
      expect(run_static(root)).to be(true)
      expect(messages).to include([:info, 'No staged changes; static checks skipped.'])
    end
  end

  it 'does not lint a staged deletion of a file that had offenses' do
    with_pre_commit_repo do |root|
      write_file(root, 'gone.rb', "x=1\n")
      commit_all(root, 'add a file with offenses')
      run_git(root, 'rm', '-q', 'gone.rb')
      expect(run_static(root)).to be(true)
    end
  end

  it 'respects RuboCop exclusions for staged files' do
    with_pre_commit_repo do |root|
      write_file(root, '.rubocop.yml', <<~YAML)
        AllCops:
          DisabledByDefault: true
          TargetRubyVersion: 3.4
          Exclude:
            - 'vendor/**/*'
        Layout/SpaceAroundOperators:
          Enabled: true
      YAML
      commit_all(root, 'exclude vendor')
      stage_file(root, 'vendor/thing.rb', "x=1\n")
      expect(run_static(root)).to be(true)
    end
  end

  it 'lints non-ASCII paths from the index' do
    with_pre_commit_repo do |root|
      stage_file(root, 'app/models/café.rb', clean_ruby)
      expect(run_static(root)).to be(true)
      stage_file(root, 'lib/naïve.rb', "x=1\n")
      expect(run_static(root)).to be(false)
    end
  end

  it 'runs the full RuboCop scan when the RuboCop config is staged' do
    with_pre_commit_repo do |root|
      write_file(root, 'legacy.rb', "x=1\n")
      commit_all(root, 'committed offense')
      stage_file(root, 'clean.rb', clean_ruby)
      expect(run_static(root)).to be(true)

      write_file(root, '.rubocop.yml', "#{File.read(File.join(root, '.rubocop.yml'))}# touched\n")
      run_git(root, 'add', '.rubocop.yml')
      expect(run_static(root)).to be(false)
    end
  end

  it 'passes the full RuboCop scan when every tracked file is clean' do
    with_pre_commit_repo do |root|
      write_file(root, 'clean.rb', clean_ruby)
      commit_all(root, 'clean file')
      write_file(root, '.rubocop.yml', "#{File.read(File.join(root, '.rubocop.yml'))}# touched\n")
      run_git(root, 'add', '.rubocop.yml')
      expect(run_static(root)).to be(true)
    end
  end

  it 'blocks a malformed RuboCop config' do
    with_pre_commit_repo do |root|
      write_file(root, 'clean.rb', clean_ruby)
      commit_all(root, 'clean file')
      stage_file(root, '.rubocop.yml', "AllCops: [\n")
      expect(run_static(root)).to be(false)
    end
  end

  it 'blocks when the staged snapshot has no Brakeman baseline' do
    with_pre_commit_repo do |root|
      run_git(root, 'rm', '-q', 'config/brakeman.baseline.json')
      stage_file(root, 'app/models/widget.rb', clean_ruby)
      expect(run_static(root)).to be(false)
      expect(messages.flatten.join("\n")).to include('Missing config/brakeman.baseline.json')
    end
  end

  it 'reads the Brakeman baseline from the staged snapshot, not the working tree' do
    with_pre_commit_repo do |root|
      stage_file(root, 'app/models/widget.rb', clean_ruby)
      File.delete(File.join(root, 'config/brakeman.baseline.json'))
      expect(run_static(root)).to be(true)
    end
  end

  it 'never changes the index or the working tree' do
    with_pre_commit_repo do |root|
      stage_file(root, 'partial.rb', clean_ruby)
      write_file(root, 'partial.rb', "x=1\n")
      stage_file(root, 'dirty.rb', "x=1\n")
      write_file(root, 'untracked.rb', "y=2\n")
      before = git_state(root)
      expect(run_static(root)).to be(false)
      expect(git_state(root)).to eq(before)
      expect(File.read(File.join(root, 'dirty.rb'))).to eq("x=1\n")
    end
  end
end

RSpec.describe Ebwiki::PreCommit::BrakemanRunner do
  it 'blocks when Brakeman reports a scanner error' do
    with_pre_commit_repo do |root|
      stage_file(root, 'app/models/broken.rb', "class Broken\n  def x(\nend\n")
      staged = Ebwiki::PreCommit::StagedChanges.new(repo_root: root)
      expect { described_class.new(repo_root: root).run(staged: staged) }
        .to raise_error(Ebwiki::PreCommit::ToolFailedError, /scanner errors/)
    end
  end
end

RSpec.describe Ebwiki::PreCommit::StagedChanges do
  it 'asks for Brakeman when only a view template is staged' do
    with_pre_commit_repo do |root|
      stage_file(root, 'app/views/cases/show.html.erb', "<%= raw params[:q] %>\n")
      expect(described_class.new(repo_root: root).brakeman_needed?).to be(true)
    end
  end
end

RSpec.describe Ebwiki::PullRequest::StyleSecurityDisclosure do
  none = "## Style/security rule changes\n\nNone\n"

  def lock_diff(old_line, new_line)
    "--- a/Gemfile.lock\n+++ b/Gemfile.lock\n@@ -1 +1 @@\n-    #{old_line}\n+    #{new_line}\n"
  end

  it 'does not ask for a disclosure on a lockfile bump of an unrelated gem' do
    checker = described_class.new(
      body: 'Bumps nokogiri.', changed_files: ['Gemfile.lock'],
      dependency_diff: lock_diff('nokogiri (1.18.0)', 'nokogiri (1.19.0)')
    )
    expect(checker).not_to be_required
    expect(checker).to be_satisfied
  end

  it 'asks for a disclosure when a RuboCop plugin version changes' do
    checker = described_class.new(
      body: none, changed_files: ['Gemfile.lock'],
      dependency_diff: lock_diff('rubocop-rails (2.36.0)', 'rubocop-rails (2.37.0)')
    )
    expect(checker).not_to be_satisfied
  end

  it 'asks for a disclosure when Brakeman is added to the Gemfile' do
    diff = "--- a/Gemfile\n+++ b/Gemfile\n@@ -1 +1,2 @@\n+  gem 'brakeman', require: false\n"
    checker = described_class.new(body: none, changed_files: ['Gemfile'], dependency_diff: diff)
    expect(checker).not_to be_satisfied
  end

  it 'treats any Gemfile change as a rule change when no diff is given' do
    checker = described_class.new(body: none, changed_files: ['Gemfile.lock'])
    expect(checker).not_to be_satisfied
  end
end
