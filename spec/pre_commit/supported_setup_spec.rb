# frozen_string_literal: true

require 'fileutils'
require 'open3'
require_relative '../pre_commit_spec_helper'

RSpec.describe 'GKT-1499 supported commit-check setups' do
  let(:workspace) { Pathname.new(File.expand_path('../..', __dir__)) }
  let(:messages) { [] }
  let(:logger) { ->(level, message) { messages << [level, message] } }
  let(:clean_ruby) { "# frozen_string_literal: true\n\nx = 1\nputs x\n" }

  def run_static(root)
    Ebwiki::PreCommit::Runner.new(repo_root: root, logger: logger).call
  end

  it 'rejects a staged external inherit_from file before invoking RuboCop' do
    with_pre_commit_repo do |root|
      Dir.mktmpdir('outside-rubocop-') do |outside|
        config = File.join(outside, 'rules.yml')
        File.write(config, "AllCops:\n  DisabledByDefault: true\n")
        stage_file(root, '.rubocop.yml', "inherit_from: #{config}\n")
        stage_file(root, 'clean.rb', clean_ruby)
        expect(run_static(root)).to be(false)
        expect(messages.flatten.join("\n")).to include('inside the repository')
      end
    end
  end

  it 'rejects a symlink in a nested inherited config path' do
    with_pre_commit_repo do |root|
      Dir.mktmpdir('outside-rubocop-') do |outside|
        File.write(File.join(outside, 'rules.yml'), "AllCops:\n  DisabledByDefault: true\n")
        FileUtils.mkdir_p(File.join(root, 'config'))
        File.symlink(outside, File.join(root, 'config', 'style'))
        run_git(root, 'add', 'config/style')
        stage_file(root, '.rubocop.yml', "inherit_from: config/style/*.yml\n")
        stage_file(root, 'clean.rb', clean_ruby)
        expect(run_static(root)).to be(false)
        expect(messages.flatten.join("\n")).to include('must not be symbolic links')
      end
    end
  end

  it 'rejects a staged option file that could override the verified settings' do
    with_pre_commit_repo do |root|
      stage_file(root, '.rubocop', "--only Layout/LineLength\n")
      stage_file(root, 'clean.rb', clean_ruby)
      expect(run_static(root)).to be(false)
      expect(messages.flatten.join("\n")).to include('option files are unsupported')
    end
  end

  it 'runs a full scan when an inherited settings file has a documentation extension' do
    with_pre_commit_repo do |root|
      write_file(root, '.rubocop.yml', "inherit_from: config/style.md\n")
      write_file(root, 'config/style.md', "AllCops:\n  DisabledByDefault: true\nLayout/SpaceAroundOperators:\n  Enabled: false\n")
      write_file(root, 'legacy.rb', "# frozen_string_literal: true\nx=1\n")
      run_git(root, 'add', '.')
      run_git(root, 'commit', '-m', 'baseline old offense')
      stage_file(root, 'config/style.md', "AllCops:\n  DisabledByDefault: true\nLayout/SpaceAroundOperators:\n  Enabled: true\n")
      expect(run_static(root)).to be(false)
      expect(messages.flatten.join("\n")).to include('Layout/SpaceAroundOperators')
    end
  end

  it 'does not skip a documentation extension explicitly included by the staged RuboCop config' do
    with_pre_commit_repo do |root|
      write_file(root, '.rubocop.yml', <<~YAML)
        AllCops:
          DisabledByDefault: true
          Include:
            - '**/*.md'
        Layout/SpaceAroundOperators:
          Enabled: true
      YAML
      run_git(root, 'add', '.rubocop.yml')
      run_git(root, 'commit', '-m', 'include markdown as Ruby input')
      stage_file(root, 'custom.md', "# frozen_string_literal: true\nx=1\n")
      expect(run_static(root)).to be(false)
      expect(messages.flatten.join("\n")).to include('Layout/SpaceAroundOperators')
    end
  end

  it 'rejects a missing staged root config instead of reading a personal config' do
    with_pre_commit_repo do |root|
      run_git(root, 'rm', '.rubocop.yml')
      stage_file(root, 'clean.rb', clean_ruby)
      expect(run_static(root)).to be(false)
      expect(messages.flatten.join("\n")).to include('.rubocop.yml')
    end
  end

  it 'rejects the staged RuboCop dependency version before starting the scanner' do
    with_pre_commit_repo do |root|
      stage_file(root, 'Gemfile', "source 'https://rubygems.org'\ngem 'rubocop'\n")
      stage_file(root, 'Gemfile.lock', <<~LOCKFILE)
        GEM
          remote: https://rubygems.org/
          specs:
            pre-commit (#{Gem.loaded_specs.fetch('pre-commit').version})
            rubocop (#{Gem.loaded_specs.fetch('rubocop').version})
              rubocop-ast (>= 1.0)
            rubocop-ast (99.0.0)

        PLATFORMS
          ruby

        DEPENDENCIES
          pre-commit
          rubocop
      LOCKFILE
      stage_file(root, 'clean.rb', clean_ruby)
      expect(run_static(root)).to be(false)
      expect(messages.flatten.join("\n")).to include('RuboCop toolchain differs for rubocop-ast')
    end
  end

  it 'accepts the actual repository lockfile in a staged snapshot' do
    with_pre_commit_repo do |root|
      stage_file(root, 'Gemfile', File.read(workspace.join('Gemfile')))
      stage_file(root, 'Gemfile.lock', File.read(workspace.join('Gemfile.lock')))
      staged = Ebwiki::PreCommit::StagedChanges.new(repo_root: root)
      Ebwiki::PreCommit::Snapshot.new(repo_root: root).with_staged_app do |copy|
        expect { Ebwiki::PreCommit::RubocopSetup.new(copy).validate!(staged: staged) }
          .not_to raise_error
      end
    end
  end

  it 'refuses new shared hook installs and refuses to run an installed managed hook from a worktree' do
    with_pre_commit_repo do |root|
      installer = workspace.join('script/install-pre-commit').to_s
      expect(system('bash', installer, chdir: root)).to be(true)
      hook = File.join(root, '.git', 'hooks', 'pre-commit')
      original = File.binread(hook)
      Dir.mktmpdir('worktree-') do |parent|
        linked = File.join(parent, 'linked')
        run_git(root, 'worktree', 'add', '--detach', linked, 'HEAD')
        [root, linked].each do |location|
          out, status = Open3.capture2e('bash', installer, chdir: location)
          expect(status.success?).to be(false)
          expect(out).to include('linked-worktree repository')
        end
        stage_file(linked, 'changed.rb', clean_ruby)
        out, status = Open3.capture2e('git', 'commit', '-m', 'unsupported', chdir: linked)
        expect(status.success?).to be(false)
        expect(out).to include('Linked worktrees are unsupported')
        expect(File.binread(hook)).to eq(original)
      end
    end
  end

  it 'refuses a symlinked hook directory without creating a hook at its target' do
    with_pre_commit_repo do |root|
      Dir.mktmpdir('external-hooks-') do |outside|
        hooks = File.join(root, '.git', 'hooks')
        FileUtils.rm_rf(hooks)
        File.symlink(outside, hooks)
        out, status = Open3.capture2e('bash', workspace.join('script/install-pre-commit').to_s, chdir: root)
        expect(status.success?).to be(false)
        expect(out).to include('shared core.hooksPath')
        expect(File.exist?(File.join(outside, 'pre-commit'))).to be(false)
      end
    end
  end
end
