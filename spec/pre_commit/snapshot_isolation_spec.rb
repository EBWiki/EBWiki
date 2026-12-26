# frozen_string_literal: true

require 'fileutils'
require 'open3'
require 'timeout'
require_relative '../pre_commit_spec_helper'

RSpec.describe 'GKT-1499 snapshot and isolation repairs' do
  let(:workspace) { File.expand_path('../..', __dir__) }

  it 'reports an unreadable staged blob instead of hanging on a large index' do
    with_pre_commit_repo do |root|
      stage_file(root, 'big.txt', "#{'x' * 200}\n" * 10)
      oid = capture_git(root, 'rev-parse', ':big.txt').strip
      # Enough entries to fill both pipes: the object ids going in and the blobs coming out.
      entries = ["100644 #{'de' * 20}\t000-missing.txt"]
      entries += (1..4000).map { |i| format("100644 %s\tcopy-%04d.txt", oid, i) }
      _out, status = Open3.capture2('git', 'update-index', '--index-info',
                                    stdin_data: "#{entries.join("\n")}\n", chdir: root)
      expect(status).to be_success

      snapshot = Ebwiki::PreCommit::Snapshot.new(repo_root: root)
      expect do
        Timeout.timeout(30) { snapshot.with_staged_app { |_dir| nil } }
      end.to raise_error(Ebwiki::PreCommit::ToolFailedError, /000-missing\.txt/)
    end
  end

  it 'passes a project-local gem path to the snapshot RuboCop run as an absolute path' do
    with_pre_commit_repo do |root|
      write_file(root, '.bundle/config', "---\nBUNDLE_PATH: \"vendor/bundle\"\nBUNDLE_WITHOUT: \"production\"\n")
      runner = Ebwiki::PreCommit::RubocopRunner.new(repo_root: root)

      env = runner.send(:local_bundle_env)

      expect(env['BUNDLE_PATH']).to eq(File.join(root, 'vendor/bundle'))
      expect(env['BUNDLE_WITHOUT']).to eq('production')
    end
  end

  it 'treats a deleted or renamed glob-inherited rule file as a rule change' do
    with_pre_commit_repo do |root|
      write_file(root, '.rubocop.yml', "inherit_from:\n  - .rubocop_custom/*.yml\n")
      resolver = Ebwiki::PreCommit::RubocopConfigResolver

      # No file matches the glob any more, which is the state after deleting the last one.
      expect(resolver.inherited_change?(root, ['.rubocop_custom/strict.yml'])).to be(true)
      expect(resolver.inherited_change?(root, ['app/models/case.rb'])).to be(false)

      write_file(root, '.rubocop.yml', "inherit_from:\n  - config/style/*.yml\n")
      disclosure = Ebwiki::PullRequest::StyleSecurityDisclosure.new(
        body: "## Style/security rule changes\n\nNone\n",
        changed_files: ['config/style/removed.yml'],
        repo_root: root
      )
      expect(disclosure).to be_required
    end
  end

  it 'leaves a symlinked hook destination and its target unchanged' do
    with_pre_commit_repo do |root|
      install = File.join(workspace, 'script/install-pre-commit')
      hook = File.join(root, '.git/hooks/pre-commit')
      target = File.join(root, 'shared-hook')
      File.write(target, "# ebwiki-pre-commit hook\nshared\n")
      FileUtils.mkdir_p(File.dirname(hook))
      File.symlink(target, hook)

      expect(system('bash', install, chdir: root, out: File::NULL)).to be(false)
      expect(File.symlink?(hook)).to be(true)
      expect(File.read(target)).to eq("# ebwiki-pre-commit hook\nshared\n")

      File.delete(target) # a dangling link must not be written through either
      expect(system('bash', install, chdir: root, out: File::NULL)).to be(false)
      expect(File.exist?(target)).to be(false)
    end
  end
end
