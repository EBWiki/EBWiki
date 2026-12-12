# frozen_string_literal: true

require_relative '../pre_commit_spec_helper'

RSpec.describe Ebwiki::PreCommit::Autocorrector do
  let(:spacing_offense) { "# frozen_string_literal: true\n\nx=1\n" }
  let(:fixed) { "# frozen_string_literal: true\n\nx = 1\n" }

  def run_static(root)
    Ebwiki::PreCommit::Runner.new(repo_root: root, logger: ->(*) {}).call
  end

  def opt_in(root)
    run_git(root, 'config', 'ebwiki.autocorrect', 'true')
  end

  def staged_blob(root, path)
    capture_git(root, 'show', ":#{path}")
  end

  it 'fixes a staged offense, stages the fix and lets the commit through' do
    with_pre_commit_repo do |root|
      opt_in(root)
      stage_file(root, 'dirty.rb', spacing_offense)

      expect(run_static(root)).to be(true)
      expect(staged_blob(root, 'dirty.rb')).to eq(fixed)
      expect(File.read(File.join(root, 'dirty.rb'))).to eq(fixed)
    end
  end

  it 'changes nothing when the contributor has not opted in' do
    with_pre_commit_repo do |root|
      stage_file(root, 'dirty.rb', spacing_offense)

      expect(run_static(root)).to be(false)
      expect(staged_blob(root, 'dirty.rb')).to eq(spacing_offense)
    end
  end

  it 'leaves a file with unstaged edits alone and still blocks the commit' do
    with_pre_commit_repo do |root|
      opt_in(root)
      stage_file(root, 'partial.rb', spacing_offense)
      write_file(root, 'partial.rb', "#{spacing_offense}y=2\n")

      expect(run_static(root)).to be(false)
      expect(staged_blob(root, 'partial.rb')).to eq(spacing_offense)
      expect(File.read(File.join(root, 'partial.rb'))).to eq("#{spacing_offense}y=2\n")
    end
  end

  it 'stages the safe fixes and still blocks offenses it cannot fix safely' do
    with_pre_commit_repo do |root|
      opt_in(root)
      stage_file(root, 'no_magic_comment.rb', "x=1\n")

      expect(run_static(root)).to be(false)
      expect(staged_blob(root, 'no_magic_comment.rb')).to eq("x = 1\n")
    end
  end

  it 'leaves an already clean file untouched' do
    with_pre_commit_repo do |root|
      opt_in(root)
      stage_file(root, 'clean.rb', fixed)
      git = Ebwiki::PreCommit::GitCommand.new(repo_root: root)
      staged = Ebwiki::PreCommit::StagedChanges.new(repo_root: root, git: git)

      expect(described_class.new(repo_root: root, git: git).run(staged: staged)).to eq([])
    end
  end

  it 'restores the working tree when staging the fix fails' do
    with_pre_commit_repo do |root|
      opt_in(root)
      stage_file(root, 'dirty.rb', spacing_offense)
      git = Ebwiki::PreCommit::GitCommand.new(repo_root: root)
      staged = Ebwiki::PreCommit::StagedChanges.new(repo_root: root, git: git)
      allow(git).to receive(:run!).and_call_original
      allow(git).to receive(:run!).with('add', '--', 'dirty.rb')
                                  .and_raise(Ebwiki::PreCommit::ToolFailedError.new('git add failed'))

      expect { described_class.new(repo_root: root, git: git).run(staged: staged) }
        .to raise_error(Ebwiki::PreCommit::ToolFailedError)
      expect(File.read(File.join(root, 'dirty.rb'))).to eq(spacing_offense)
      expect(staged_blob(root, 'dirty.rb')).to eq(spacing_offense)
    end
  end

  it 'skips a partial commit, which runs the hook on a temporary index' do
    with_pre_commit_repo do |root|
      opt_in(root)
      stage_file(root, 'dirty.rb', spacing_offense)
      git = Ebwiki::PreCommit::GitCommand.new(repo_root: root)
      staged = Ebwiki::PreCommit::StagedChanges.new(repo_root: root, git: git)
      env = { 'GIT_INDEX_FILE' => File.join(root, '.git', 'next-index-123.lock') }

      expect(described_class.new(repo_root: root, git: git, env: env).run(staged: staged)).to eq([])
      expect(File.read(File.join(root, 'dirty.rb'))).to eq(spacing_offense)
      expect(staged_blob(root, 'dirty.rb')).to eq(spacing_offense)
    end
  end

  it 'corrects a file whose working copy differs from the index only by line endings' do
    with_pre_commit_repo do |root|
      opt_in(root)
      run_git(root, 'config', 'core.autocrlf', 'true')
      stage_file(root, 'crlf.rb', spacing_offense.gsub("\n", "\r\n"))

      expect(run_static(root)).to be(true)
      expect(staged_blob(root, 'crlf.rb')).to eq(fixed)
    end
  end

  it 'leaves a file alone when it is edited while RuboCop runs' do
    with_pre_commit_repo do |root|
      opt_in(root)
      stage_file(root, 'dirty.rb', spacing_offense)
      git = Ebwiki::PreCommit::GitCommand.new(repo_root: root)
      staged = Ebwiki::PreCommit::StagedChanges.new(repo_root: root, git: git)
      autocorrector = described_class.new(repo_root: root, git: git)
      allow(autocorrector).to receive(:autocorrected_source).and_wrap_original do |original, *args|
        original.call(*args).tap { write_file(root, 'dirty.rb', "#{spacing_offense}y=2\n") }
      end

      expect(autocorrector.run(staged: staged)).to eq([])
      expect(File.read(File.join(root, 'dirty.rb'))).to eq("#{spacing_offense}y=2\n")
      expect(staged_blob(root, 'dirty.rb')).to eq(spacing_offense)
    end
  end

  describe '.enabled?' do
    it 'reads the git config key' do
      with_pre_commit_repo do |root|
        git = Ebwiki::PreCommit::GitCommand.new(repo_root: root)
        expect(described_class.enabled?(git: git, env: {})).to be(false)

        opt_in(root)
        expect(described_class.enabled?(git: git, env: {})).to be(true)
      end
    end

    it 'accepts the real index and its lock file, not a partial-commit index' do
      expect(described_class.commit_index?({})).to be(true)
      expect(described_class.commit_index?('GIT_INDEX_FILE' => '/repo/.git/index.lock')).to be(true)
      expect(described_class.commit_index?('GIT_INDEX_FILE' => '/repo/.git/index')).to be(true)
      expect(described_class.commit_index?('GIT_INDEX_FILE' => '/repo/.git/next-index-9.lock'))
        .to be(false)
    end

    it 'lets the environment variable override the git config' do
      with_pre_commit_repo do |root|
        opt_in(root)
        git = Ebwiki::PreCommit::GitCommand.new(repo_root: root)

        expect(described_class.enabled?(git: git, env: { 'EBWIKI_PRE_COMMIT_AUTOCORRECT' => '0' }))
          .to be(false)
        expect(described_class.enabled?(git: Ebwiki::PreCommit::GitCommand.new(repo_root: Dir.tmpdir),
                                        env: { 'EBWIKI_PRE_COMMIT_AUTOCORRECT' => '1' })).to be(true)
      end
    end
  end
end
