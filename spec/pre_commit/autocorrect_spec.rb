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

  describe '.enabled?' do
    it 'reads the git config key' do
      with_pre_commit_repo do |root|
        git = Ebwiki::PreCommit::GitCommand.new(repo_root: root)
        expect(described_class.enabled?(git: git, env: {})).to be(false)

        opt_in(root)
        expect(described_class.enabled?(git: git, env: {})).to be(true)
      end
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
