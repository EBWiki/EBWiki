# frozen_string_literal: true

require 'fileutils'
require 'open3'
require 'pathname'
require 'tmpdir'
require_relative '../pre_commit_spec_helper'

RSpec.describe 'GKT-1499 review repairs' do
  let(:workspace) { Pathname.new(File.expand_path('../..', __dir__)) }
  let(:messages) { [] }
  let(:logger) { ->(level, msg) { messages << [level, msg] } }
  let(:clean_ruby) { "# frozen_string_literal: true\n\nx = 1\nputs x\n" }

  def run_static(root)
    Ebwiki::PreCommit::Runner.new(repo_root: root, logger: logger).call
  end

  def copy_hook_runtime(root)
    FileUtils.cp_r(workspace.join('lib'), File.join(root, 'lib'))
    FileUtils.mkdir_p(File.join(root, 'bin'))
    FileUtils.cp(workspace.join('bin/ebwiki-pre-commit'), File.join(root, 'bin/ebwiki-pre-commit'))
    FileUtils.mkdir_p(File.join(root, 'config'))
    FileUtils.cp(workspace.join('config/pre_commit.yml'), File.join(root, 'config/pre_commit.yml'))
    FileUtils.cp(workspace.join('Rakefile'), File.join(root, 'Rakefile'))
    FileUtils.mkdir_p(File.join(root, 'script'))
    FileUtils.cp(workspace.join('script/install-pre-commit'), File.join(root, 'script/install-pre-commit'))
    FileUtils.chmod(0o755, File.join(root, 'bin/ebwiki-pre-commit'))
    FileUtils.chmod(0o755, File.join(root, 'script/install-pre-commit'))
  end

  describe 'installed hook and config/pre_commit.yml' do
    it 'runs the managed staged checker and ignores unstaged console.log in JavaScript' do
      with_pre_commit_repo do |root|
        copy_hook_runtime(root)
        expect(system('bash', File.join(root, 'script/install-pre-commit'), chdir: root)).to be(true)

        stage_file(root, 'app/assets/javascripts/clean.js', "const value = 1;\n")
        write_file(root, 'app/assets/javascripts/clean.js', "console.log('unstaged debug');\n")

        stdout, stderr, status = Open3.capture3(File.join(root, '.git/hooks/pre-commit'), chdir: root)
        expect(status.success?).to be(true), "hook failed: #{stdout}\n#{stderr}"
      end
    end

    it 'blocks the real legacy hook, then migrates it and checks the staged content' do
      with_pre_commit_repo do |root|
        copy_hook_runtime(root)
        expect(system('bundle', 'exec', 'pre-commit', 'install', chdir: root)).to be(true)
        stage_file(root, 'dirty.rb', "# frozen_string_literal: true\nx=1\n")
        out, err, status = Open3.capture3('git', 'commit', '-m', 'unsafe', chdir: root)
        expect(status.success?).to be(false)
        expect(out + err).to include('script/install-pre-commit')

        expect(system('bash', File.join(root, 'script/install-pre-commit'), chdir: root)).to be(true)
        out, err, status = Open3.capture3('git', 'commit', '-m', 'unsafe', chdir: root)
        expect(status.success?).to be(false), "hook unexpectedly passed: #{out}\n#{err}"
        stage_file(root, 'dirty.rb', "# frozen_string_literal: true\nx = 1\nputs x\n")
        expect(system('git', 'commit', '-m', 'clean', chdir: root)).to be(true)
      end
    end

    it 'preserves a custom hook containing PreCommit.run byte-for-byte' do
      with_pre_commit_repo do |root|
        copy_hook_runtime(root)
        hook = File.join(root, '.git/hooks/pre-commit')
        custom = "#!/usr/bin/env bash\necho team-check\nbundle exec ruby -e 'PreCommit.run'\n"
        File.write(hook, custom)
        FileUtils.chmod(0o755, hook)

        expect(system('bash', File.join(root, 'script/install-pre-commit'), chdir: root)).to be(false)
        expect(File.read(hook)).to eq(custom)
      end
    end

    it 'refuses to install into a shared core.hooksPath directory' do
      with_pre_commit_repo do |root|
        copy_hook_runtime(root)
        Dir.mktmpdir('shared-hooks-') do |shared_hooks|
          run_git(root, 'config', '--local', 'core.hooksPath', shared_hooks)
          _out, err, status = Open3.capture3('bash', File.join(root, 'script/install-pre-commit'), chdir: root)
          expect(status.success?).to be(false)
          expect(err).to include('shared core.hooksPath')
          expect(File.exist?(File.join(shared_hooks, 'pre-commit'))).to be(false)
        end
      end
    end
  end

  describe 'staged RuboCop config, target discovery, and bundle isolation' do
    it 'uses staged .rubocop.yml for ordinary Ruby scans rather than working-tree rules' do
      with_pre_commit_repo do |root|
        stage_file(root, 'dirty.rb', "# frozen_string_literal: true\n\nx=1\n")
        # Unstaged edit disables the cop in the working tree only
        write_file(root, '.rubocop.yml', "AllCops:\n  DisabledByDefault: true\n")

        expect(run_static(root)).to be(false)
      end
    end

    it 'discovers .jb templates, extensionless Ruby scripts, and custom AllCops/Include targets' do
      with_pre_commit_repo do |root|
        write_file(root, '.rubocop.yml', <<~YAML)
          AllCops:
            DisabledByDefault: true
            TargetRubyVersion: 3.4
            Include:
              - '**/*.rb'
              - '**/*.jb'
              - '**/*.customruby'
          Layout/SpaceAroundOperators:
            Enabled: true
        YAML
        run_git(root, 'add', '.rubocop.yml')
        run_git(root, 'commit', '-m', 'add custom include')

        stage_file(root, 'app/views/cases/item.json.jb', "x=1\n")
        expect(run_static(root)).to be(false)

        run_git(root, 'reset', '--hard', 'HEAD')
        stage_file(root, 'bin/my_tool', "#!/usr/bin/env ruby\nx=1\n")
        expect(run_static(root)).to be(false)

        run_git(root, 'reset', '--hard', 'HEAD')
        stage_file(root, 'lib/extra.customruby', "x=1\n")
        expect(run_static(root)).to be(false)
      end
    end

    it 'checks the staged lockfile and names the tool that differs from the installed one' do
      with_pre_commit_repo do |root|
        stage_file(root, 'Gemfile', "source 'https://rubygems.org'\ngem 'rubocop', '= 99.99.99'\n")
        stage_file(root, 'Gemfile.lock', <<~LOCKFILE)
          GEM
            remote: https://rubygems.org/
            specs:
              rubocop (99.99.99)

          PLATFORMS
            ruby

          DEPENDENCIES
            rubocop (= 99.99.99)
        LOCKFILE
        stage_file(root, 'app.rb', clean_ruby)
        # Restore a different working-tree Gemfile so only the staged snapshot has 99.99.99
        write_file(root, 'Gemfile', "source 'https://rubygems.org'\n")

        expect(run_static(root)).to be(false)
        expect(messages.flatten.join("\n")).to include('RuboCop toolchain differs for rubocop.')
      end
    end
  end

  describe 'Brakeman policy validation and alternate ignore_file protection' do
    it 'rejects a staged Brakeman lockfile that disagrees with the loaded scanner' do
      with_pre_commit_repo do |root|
        stage_file(root, 'Gemfile.lock', <<~LOCKFILE)
          GEM
            remote: https://rubygems.org/
            specs:
              brakeman (99.0.0)

          PLATFORMS
            ruby

          DEPENDENCIES
            brakeman
        LOCKFILE
        stage_file(root, 'app/models/widget.rb', clean_ruby)
        staged = Ebwiki::PreCommit::StagedChanges.new(repo_root: root)
        runner = Ebwiki::PreCommit::BrakemanRunner.new(repo_root: root)
        expect { runner.run(staged: staged) }.to raise_error(Ebwiki::PreCommit::ToolFailedError, /version differs/)
      end
    end

    it 'refuses a symlinked scanner configuration like any other staged link' do
      with_pre_commit_repo do |root|
        write_file(root, 'external.yml', "--- {}\n")
        File.symlink(File.join(root, 'external.yml'), File.join(root, 'config/brakeman.yml'))
        run_git(root, 'add', 'config/brakeman.yml')
        expect(run_static(root)).to be(false)
        expect(messages.flatten.join("\n")).to include('must not be symbolic links')
      end
    end

    it 'does not let a staged config/brakeman.yml skip checks or files' do
      with_pre_commit_repo do |root|
        stage_file(root, 'config/brakeman.yml',
                   "---\n:skip_checks:\n- CheckSQL\n:skip_files:\n- app/controllers/evil_controller.rb\n")
        stage_file(root, 'app/controllers/evil_controller.rb', <<~RUBY)
          # frozen_string_literal: true

          class EvilController < ApplicationController
            def show
              User.where("id = \#{params[:id]}")
            end
          end
        RUBY

        expect(run_static(root)).to be(false)
        expect(messages.flatten.join("\n")).to include('unapproved warnings')
      end
    end

    it 'blocks before scanning when config/brakeman.ignore is missing or malformed' do
      with_pre_commit_repo do |root|
        run_git(root, 'rm', '-q', 'config/brakeman.ignore')
        stage_file(root, 'app/models/widget.rb', clean_ruby)
        expect(run_static(root)).to be(false)
        expect(messages.flatten.join("\n")).to include('Missing config/brakeman.ignore')
      end
    end

    it 'blocks when approved_fingerprints is not a JSON array of strings' do
      with_pre_commit_repo do |root|
        stage_file(root, 'config/brakeman.baseline.json', '{"approved_fingerprints": "not-an-array"}')
        stage_file(root, 'app/models/widget.rb', clean_ruby)
        expect(run_static(root)).to be(false)
        expect(messages.flatten.join("\n")).to include('Invalid config/brakeman.baseline.json')
      end
    end

    it 'does not allow an alternate ignore_file in config/brakeman.yml to hide warnings' do
      with_pre_commit_repo do |root|
        evil_code = <<~RUBY
          # frozen_string_literal: true

          class EvilController < ApplicationController
            def show
              User.where("id = \#{params[:id]}")
            end
          end
        RUBY
        stage_file(root, 'app/controllers/evil_controller.rb', evil_code)
        stage_file(root, 'config/brakeman.yml', "---\n:ignore_file: config/alt_ignore.json\n")
        stage_file(root, 'config/alt_ignore.json', <<~JSON)
          {"ignored_warnings": [
            {"fingerprint": "56a32d0e454ac2811d1b8213392430a4c592c7715b80b95dde2a5b9a9c9c96e7"},
            {"fingerprint": "43db8855dadeaee27a89f79bf67c6c062aac022a697c3c9d2620a4b82627435e"}
          ]}
        JSON

        expect(run_static(root)).to be(false)
        expect(messages.flatten.join("\n")).to include('unapproved warnings')
      end
    end
  end

  describe 'snapshot symlink safety' do
    it 'never overwrites external symlink targets when replacing a symlink with a regular file' do
      with_pre_commit_repo do |root|
        Dir.mktmpdir('external-target-') do |ext|
          secret = File.join(ext, 'outside.txt')
          File.write(secret, 'untouched')

          File.symlink(secret, File.join(root, 'link.txt'))
          run_git(root, 'add', 'link.txt')
          run_git(root, 'commit', '-m', 'add symlink')

          File.unlink(File.join(root, 'link.txt'))
          stage_file(root, 'link.txt', 'overwritten-if-buggy')

          Ebwiki::PreCommit::Snapshot.new(repo_root: root).with_staged_app do |snap|
            expect(File.symlink?(File.join(snap, 'link.txt'))).to be(false)
            expect(File.read(File.join(snap, 'link.txt'))).to eq('overwritten-if-buggy')
          end
          expect(File.read(secret)).to eq('untouched')
        end
      end
    end

    it 'refuses a file that is staged as a symbolic link' do
      with_pre_commit_repo do |root|
        stage_file(root, 'target.txt', "hello\n")
        stage_file(root, 'link.txt', "plain\n")
        run_git(root, 'commit', '-m', 'plain files')

        File.unlink(File.join(root, 'link.txt'))
        File.symlink('target.txt', File.join(root, 'link.txt'))
        run_git(root, 'add', 'link.txt')

        expect { Ebwiki::PreCommit::Snapshot.new(repo_root: root).with_staged_app { nil } }
          .to raise_error(Ebwiki::PreCommit::ToolFailedError, /symbolic links: "link.txt"/)
      end
    end
  end

  describe 'rename sources and scanner config triggers' do
    it 'triggers Brakeman when a Ruby file is renamed to docs, and full RuboCop when .rubocop.yml is renamed' do
      with_pre_commit_repo do |root|
        stage_file(root, 'app/models/widget.rb', clean_ruby)
        run_git(root, 'commit', '-m', 'add model')
        FileUtils.mkdir_p(File.join(root, 'docs'))
        run_git(root, 'mv', 'app/models/widget.rb', 'docs/widget.md')

        staged = Ebwiki::PreCommit::StagedChanges.new(repo_root: root)
        expect(staged.docs_only?).to be(false)
        expect(staged.brakeman_needed?).to be(true)
        expect(staged.lintable_paths).to eq(['docs/widget.md'])

        run_git(root, 'reset', '--hard', 'HEAD')
        FileUtils.mkdir_p(File.join(root, 'docs'))
        run_git(root, 'mv', '.rubocop.yml', 'docs/rubocop_backup.md')
        staged_rename = Ebwiki::PreCommit::StagedChanges.new(repo_root: root)
        expect(staged_rename.rubocop_full_tree?).to be(true)
      end
    end

    it 'triggers Brakeman on config/brakeman.yml and .ruby-version' do
      with_pre_commit_repo do |root|
        stage_file(root, 'config/brakeman.yml', "---\n:quiet: true\n")
        expect(Ebwiki::PreCommit::StagedChanges.new(repo_root: root).brakeman_needed?).to be(true)

        run_git(root, 'reset', '--hard', 'HEAD')
        stage_file(root, '.ruby-version', "3.4.13\n")
        staged = Ebwiki::PreCommit::StagedChanges.new(repo_root: root)
        expect(staged.brakeman_needed?).to be(true)
        expect(staged.rubocop_full_tree?).to be(true)
      end
    end
  end

  describe 'PR style/security disclosure hardening' do
    it 'requires disclosure for config/brakeman.yml and nested .rubocop.yml' do
      none = "## Style/security rule changes\n\nNone\n"
      expect(Ebwiki::PullRequest::StyleSecurityDisclosure.new(
        body: none, changed_files: ['config/brakeman.yml']
      )).not_to be_satisfied
      expect(Ebwiki::PullRequest::StyleSecurityDisclosure.new(
        body: none, changed_files: ['app/models/.rubocop.yml']
      )).not_to be_satisfied
    end

    it 'rejects quoted headings, fenced headings, and HTML-comment-only answers' do
      quoted = "> ## Style/security rule changes\n> Enabled cop X.\n"
      fenced = "```markdown\n## Style/security rule changes\nEnabled cop X.\n```\n"
      comment_only = "## Style/security rule changes\n\n<!-- fill in before merge -->\n"

      [quoted, fenced, comment_only].each do |body|
        checker = Ebwiki::PullRequest::StyleSecurityDisclosure.new(
          body: body, changed_files: ['.rubocop.yml']
        )
        expect(checker).not_to be_satisfied
      end
    end

    it 'treats binary manifest diffs as requiring disclosure and classifies text diffs with --text' do
      binary = Ebwiki::PullRequest::StyleSecurityDisclosure.new(
        body: "## Style/security rule changes\n\nNone\n",
        changed_files: ['Gemfile.lock'],
        dependency_diff: "Binary files a/Gemfile.lock and b/Gemfile.lock differ\n"
      )
      expect(binary).to be_required
      expect(binary).not_to be_satisfied
    end
    it 'catches renamed .rubocop.yml and binary-attributed Gemfile.lock bumps via disclosure script' do
      with_pre_commit_repo do |root|
        FileUtils.mkdir_p(File.join(root, 'lib/ebwiki/pull_request'))
        FileUtils.cp(
          workspace.join('lib/ebwiki/pull_request/style_security_disclosure.rb'),
          File.join(root, 'lib/ebwiki/pull_request/style_security_disclosure.rb')
        )
        FileUtils.mkdir_p(File.join(root, 'lib/ebwiki/pre_commit'))
        FileUtils.cp(
          workspace.join('lib/ebwiki/pre_commit/rubocop_config_resolver.rb'),
          File.join(root, 'lib/ebwiki/pre_commit/rubocop_config_resolver.rb')
        )
        FileUtils.mkdir_p(File.join(root, 'script'))
        FileUtils.cp(
          workspace.join('script/check_pr_style_security_disclosure.rb'),
          File.join(root, 'script/check_pr_style_security_disclosure.rb')
        )
        write_file(root, '.gitattributes', "Gemfile.lock binary\n")
        write_file(root, 'Gemfile.lock', "GEM\n  specs:\n    rubocop (1.88.0)\n")
        run_git(root, 'add', '.')
        run_git(root, 'commit', '-m', 'base')
        base_sha = capture_git(root, 'rev-parse', 'HEAD').strip

        write_file(root, 'Gemfile.lock', "GEM\n  specs:\n    rubocop (1.88.2)\n")
        run_git(root, 'add', 'Gemfile.lock')
        run_git(root, 'commit', '-m', 'bump rubocop under binary attr')

        env = { 'PR_BASE_SHA' => base_sha, 'PR_BODY' => "## Style/security rule changes\n\nNone\n" }
        _out, err, status = Open3.capture3(env, 'ruby', 'script/check_pr_style_security_disclosure.rb', chdir: root)
        expect(status.success?).to be(false)
        expect(err).to include('Gemfile.lock')

        run_git(root, 'reset', '--hard', base_sha)
        FileUtils.mkdir_p(File.join(root, 'docs'))
        FileUtils.mkdir_p(File.join(root, 'docs'))
        run_git(root, 'mv', '.rubocop.yml', 'docs/rubocop_backup.md')
        run_git(root, 'commit', '-m', 'rename rubocop config')

        _out, err, status = Open3.capture3(env, 'ruby', 'script/check_pr_style_security_disclosure.rb', chdir: root)
        expect(status.success?).to be(false)
        expect(err).to include('.rubocop.yml')
      end
    end
  end

  describe 'CI workflows' do
    it 'runs disclosure check on pull_request edited events and excludes pre_commit specs from Rails rspec' do
      disclosure_wf = File.read(workspace.join('.github/workflows/pr-style-security-disclosure.yml'))
      expect(disclosure_wf).to include('edited')

      ci_wf = File.read(workspace.join('.github/workflows/ci.yml'))
      expect(ci_wf).to include('--exclude-pattern "spec/pre_commit/**/*_spec.rb"')
      expect(ci_wf).not_to include('pr-style-security-disclosure:')
    end
  end

  describe 'CodeRabbit hardening on 6c0d4d2' do
    it 'materializes raw staged bytes without gitattributes EOL or smudge conversions' do
      with_pre_commit_repo do |root|
        stage_file(root, '.gitattributes', "*.rb text eol=crlf filter=cleanfix\n")
        stage_file(root, 'app/models/raw.rb', "# frozen_string_literal: true\n\nx=1\n")
        run_git(root, 'config', 'filter.cleanfix.smudge', "sed 's/x=1/x = 1/g'")
        run_git(root, 'config', 'filter.cleanfix.clean', 'cat')

        write_file(root, '.gitattributes', "*.rb text eol=crlf\n")

        stage_file(root, 'bin/helper', "#!/bin/sh\necho ok\n")
        run_git(root, 'update-index', '--chmod=+x', 'bin/helper')
        Ebwiki::PreCommit::Snapshot.new(repo_root: root).with_staged_app do |snap|
          raw = File.binread(File.join(snap, 'app/models/raw.rb'))
          expect(raw).to eq("# frozen_string_literal: true\n\nx=1\n")
          expect(raw).not_to include("\r\n")
          expect(File.executable?(File.join(snap, 'bin/helper'))).to be(true)
        end
      end
    end

    it 'expands inherit_from globs and runs full-tree RuboCop when a matching file is staged' do
      with_pre_commit_repo do |root|
        stage_file(root, '.rubocop.yml', "inherit_from:\n  - config/style/*.yml\n")
        stage_file(root, 'config/style/rules.yml', "Style/StringLiterals:\n  Enabled: false\n")
        stage_file(root, 'app/models/legacy.rb', "# frozen_string_literal: true\n\nNAME = \"double\"\n")
        run_git(root, 'commit', '-m', 'add globbed config and legacy file')

        stage_file(root, 'config/style/rules.yml', "Style/StringLiterals:\n  Enabled: true\n")
        expect(run_static(root)).to be(false)
      end
    end

    it 'fails closed when a staged filename contains a newline' do
      with_pre_commit_repo do |root|
        stage_file(root, "app/models/new\nline.rb", "# frozen_string_literal: true\n\nx=1\n")
        expect(run_static(root)).to be(false)
      end
    end

    it 'rejects symlinked Brakeman baseline or ignore policy files in the snapshot' do
      with_pre_commit_repo do |root|
        Dir.mktmpdir do |outside|
          outside_file = File.join(outside, 'baseline.json')
          File.write(outside_file, '{"approved_fingerprints":[]}')
          File.delete(File.join(root, 'config/brakeman.baseline.json'))
          File.symlink(outside_file, File.join(root, 'config/brakeman.baseline.json'))

          baseline = Ebwiki::PreCommit::BrakemanBaseline.new(repo_root: root)
          expect { baseline.validate! }.to raise_error(
            Ebwiki::PreCommit::UserFacingError,
            %r{Invalid config/brakeman\.baseline\.json}
          )
        end
      end
    end

    it 'requires PR disclosure for inherited RuboCop configs while exempting unrelated YAML' do
      with_pre_commit_repo do |root|
        write_file(root, '.rubocop.yml', "inherit_from:\n  - config/style/*.yml\n")
        write_file(root, 'config/style/base.yml', "AllCops:\n  NewCops: enable\n")
        write_file(root, 'config/unrelated.yml', "key: value\n")

        none = "## Style/security rule changes\n\nNone\n"
        inherited = Ebwiki::PullRequest::StyleSecurityDisclosure.new(
          body: none,
          changed_files: ['config/style/base.yml'],
          repo_root: root
        )
        expect(inherited).to be_required
        expect(inherited).not_to be_satisfied

        unrelated = Ebwiki::PullRequest::StyleSecurityDisclosure.new(
          body: none,
          changed_files: ['config/unrelated.yml'],
          repo_root: root
        )
        expect(unrelated).not_to be_required
        expect(unrelated).to be_satisfied
      end
    end

    it 'preserves HTML comment markers inside fenced and inline code spans while stripping real comments' do
      fenced_comment = <<~MD
        ```html
        <!--
        ```

        ## Style/security rule changes

        Enabled Layout/LineLength and verified the affected files.
      MD
      inline_comment = <<~MD
        ## Style/security rule changes

        Removed `<!--` placeholder and enabled Layout/LineLength.
      MD
      hidden_comment = <<~MD
        <!--
        ## Style/security rule changes

        Enabled Layout/LineLength.
        -->
      MD

      expect(Ebwiki::PullRequest::StyleSecurityDisclosure.new(
        body: fenced_comment, changed_files: ['.rubocop.yml']
      )).to be_satisfied
      expect(Ebwiki::PullRequest::StyleSecurityDisclosure.new(
        body: inline_comment, changed_files: ['.rubocop.yml']
      )).to be_satisfied
      expect(Ebwiki::PullRequest::StyleSecurityDisclosure.new(
        body: hidden_comment, changed_files: ['.rubocop.yml']
      )).not_to be_satisfied
    end

    it 'does not close a Markdown fence when trailing non-whitespace text follows the marker' do
      fake_close = <<~MD
        ```markdown
        ```not-a-closing-fence
        ## Style/security rule changes

        Enabled Layout/LineLength.
        ```
      MD

      checker = Ebwiki::PullRequest::StyleSecurityDisclosure.new(
        body: fake_close,
        changed_files: ['.rubocop.yml']
      )
      expect(checker).not_to be_satisfied
    end
  end
end
