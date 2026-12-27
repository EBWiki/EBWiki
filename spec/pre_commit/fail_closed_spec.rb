# frozen_string_literal: true

require 'brakeman'
require 'fileutils'
require 'open3'
require 'pathname'
require 'tmpdir'
require_relative '../pre_commit_spec_helper'

RSpec.describe 'GKT-1499 the commit check fails closed' do
  let(:workspace) { Pathname.new(File.expand_path('../..', __dir__)) }
  let(:messages) { [] }
  let(:logger) { ->(level, message) { messages << [level, message] } }
  let(:clean_ruby) { "# frozen_string_literal: true\n\nx = 1\nputs x\n" }
  let(:dirty_ruby) { "# frozen_string_literal: true\n\nx=1\nputs x\n" }

  def run_static(root)
    Ebwiki::PreCommit::Runner.new(repo_root: root, logger: logger).call
  end

  def commit_all(root, message)
    run_git(root, 'add', '-A')
    run_git(root, 'commit', '-q', '-m', message)
  end

  def copy_hook_runtime(root)
    %w[lib/ebwiki lib/plugins bin/ebwiki-pre-commit config/pre_commit.yml script/install-pre-commit].each do |path|
      FileUtils.mkdir_p(File.dirname(File.join(root, path)))
      FileUtils.cp_r(workspace.join(path), File.join(root, path))
    end
  end

  def install(root)
    Open3.capture3('bash', File.join(root, 'script/install-pre-commit'), chdir: root)
  end

  describe 'the staged copy' do
    it 'leaves files outside it alone when a tracked folder becomes a link' do
      with_pre_commit_repo do |root|
        Dir.mktmpdir('outside-') do |outside|
          File.write(File.join(outside, 'keep.txt'), 'keep')
          stage_file(root, 'shared/keep.txt', 'tracked')
          commit_all(root, 'a tracked folder')
          FileUtils.rm_rf(File.join(root, 'shared'))
          File.symlink(outside, File.join(root, 'shared'))
          run_git(root, 'add', '-A')

          expect { Ebwiki::PreCommit::Snapshot.new(repo_root: root).with_staged_app { nil } }
            .to raise_error(Ebwiki::PreCommit::ToolFailedError, /must not be symbolic links/)
          expect(File.read(File.join(outside, 'keep.txt'))).to eq('keep')
        end
      end
    end

    it 'refuses a link to a named pipe instead of waiting on it' do
      with_pre_commit_repo do |root|
        Dir.mktmpdir('outside-') do |outside|
          File.mkfifo(File.join(outside, 'pipe'))
          FileUtils.mkdir_p(File.join(root, 'app/models'))
          File.symlink(File.join(outside, 'pipe'), File.join(root, 'app/models/waits.rb'))
          run_git(root, 'add', 'app/models/waits.rb')

          expect { Timeout.timeout(30) { run_static(root) } }.not_to raise_error
          expect(messages.flatten.join("\n")).to include('must not be symbolic links')
        end
      end
    end

    it 'writes no report files that a staged Brakeman config asks for' do
      with_pre_commit_repo do |root|
        Dir.mktmpdir('outside-') do |outside|
          report = File.join(outside, 'report.json')
          stage_file(root, 'config/brakeman.yml', "---\n:interactive_ignore: true\n:output_files:\n- #{report}\n")
          stage_file(root, 'app/models/widget.rb', clean_ruby)

          expect(run_static(root)).to be(true), messages.flatten.join("\n")
          expect(File.exist?(report)).to be(false)
        end
      end
    end

    it 'stops the commit when Git cannot read a staged file' do
      with_pre_commit_repo do |root|
        stage_file(root, 'lost.rb', dirty_ruby)
        sha = capture_git(root, 'rev-parse', ':lost.rb').strip
        File.delete(File.join(root, '.git/objects', sha[0, 2], sha[2..]))

        expect(run_static(root)).to be(false)
      end
    end

    it 'stops the commit while the index has merge conflicts' do
      with_pre_commit_repo do |root|
        sha = capture_git(root, 'rev-parse', 'HEAD:README.md').strip
        Open3.capture2('git', 'update-index', '--index-info',
                       stdin_data: "100644 #{sha} 2\tclash.rb\n100644 #{sha} 3\tclash.rb\n", chdir: root)

        expect { Ebwiki::PreCommit::Snapshot.new(repo_root: root).with_staged_app { nil } }
          .to raise_error(Ebwiki::PreCommit::ToolFailedError, /merge conflicts/)
      end
    end
  end

  describe 'what gets linted' do
    it 'blocks a staged offense that only the working tree has fixed' do
      with_pre_commit_repo do |root|
        stage_file(root, 'partial.rb', dirty_ruby)
        write_file(root, 'partial.rb', clean_ruby)

        expect(run_static(root)).to be(false)
      end
    end

    it 'lints a file whose name starts with a space' do
      with_pre_commit_repo do |root|
        stage_file(root, ' spaced.rb', dirty_ruby)

        expect(run_static(root)).to be(false)
      end
    end

    it 'lints Ruby that lives under docs/' do
      with_pre_commit_repo do |root|
        stage_file(root, 'docs/tool.rb', dirty_ruby)

        expect(run_static(root)).to be(false)
      end
    end

    it 'scans the whole tree when a file two inherit_from steps away changes' do
      with_pre_commit_repo do |root|
        write_file(root, '.rubocop.yml', "inherit_from: config/style/base.yml\n")
        write_file(root, 'config/style/base.yml', "inherit_from: rules.yml\n")
        rules = ->(enabled) { "AllCops:\n  DisabledByDefault: true\nLayout/SpaceAroundOperators:\n  Enabled: #{enabled}\n" }
        write_file(root, 'config/style/rules.yml', rules.call(false))
        write_file(root, 'legacy.rb', dirty_ruby)
        commit_all(root, 'rule off, old offense')
        stage_file(root, 'config/style/rules.yml', rules.call(true))

        expect(run_static(root)).to be(false)
      end
    end

    it 'runs Bundler frozen and without auto-install' do
      environments = []
      allow(Open3).to receive(:capture3).and_wrap_original do |original, *args, **options|
        environments << args.first if args.include?('rubocop')
        original.call(*args, **options)
      end
      with_pre_commit_repo do |root|
        stage_file(root, 'clean.rb', clean_ruby)
        run_static(root)
      end

      expect(environments).not_to be_empty
      expect(environments).to all(include('BUNDLE_FROZEN' => 'true', 'BUNDLE_AUTO_INSTALL' => 'false'))
    end
  end

  describe 'Brakeman settings' do
    it "ignores a developer's own settings file" do
      with_pre_commit_repo do |root|
        Dir.mktmpdir('personal-') do |home|
          personal = File.join(home, 'config.yml')
          File.write(personal, "---\n:skip_checks:\n- CheckSQL\n")
          stub_const('Brakeman::CONFIG_FILES', [personal])
          stage_file(root, 'app/controllers/evil_controller.rb', <<~RUBY)
            # frozen_string_literal: true

            class EvilController < ApplicationController
              def show
                User.where("id = \#{params[:id]}")
              end
            end
          RUBY

          expect(run_static(root)).to be(false)
          expect(messages.flatten.join("\n")).to include('SQL')
        end
      end
    end
  end

  describe 'the installed hook' do
    it 'replaces every unedited hook that `pre-commit install` writes' do
      templates = Dir[File.join(Gem.loaded_specs.fetch('pre-commit').full_gem_path, 'templates/hooks/*')]
      expect(templates).not_to be_empty

      templates.each do |template|
        with_pre_commit_repo do |root|
          copy_hook_runtime(root)
          hook = File.join(root, '.git/hooks/pre-commit')
          FileUtils.cp(template, hook)
          install(root)

          expect(File.read(hook)).to include('ebwiki-pre-commit hook'), "kept #{File.basename(template)}"

          edited = "#{File.read(template)}\necho team-check\n"
          File.write(hook, edited)
          install(root)
          expect(File.read(hook)).to eq(edited)
        end
      end
    end

    it 'blocks a staged offense' do
      with_pre_commit_repo do |root|
        copy_hook_runtime(root)
        install(root)
        stage_file(root, 'dirty.rb', dirty_ruby)

        output, status = Open3.capture2e(File.join(root, '.git/hooks/pre-commit'), chdir: root)
        expect(status.success?).to be(false), output
        expect(output).to include('Layout/SpaceAroundOperators')
      end
    end

    it 'blocks the commit when the static check is not registered' do
      with_pre_commit_repo do |root|
        copy_hook_runtime(root)
        install(root)
        File.delete(File.join(root, 'config/pre_commit.yml'))
        stage_file(root, 'clean.rb', clean_ruby)

        output, status = Open3.capture2e(File.join(root, '.git/hooks/pre-commit'), chdir: root)
        expect(status.success?).to be(false), output
        expect(output).to include('not registered')
      end
    end
  end

  describe 'rule-change disclosure' do
    def disclosed?(body, changed = ['.rubocop.yml'])
      Ebwiki::PullRequest::StyleSecurityDisclosure.new(body: body, changed_files: changed).satisfied?
    end

    it 'does not count a section hidden in an HTML comment' do
      expect(disclosed?("<!--\n## Style/security rule changes\n\nEnabled a cop.\n-->\n")).to be(false)
    end

    it 'does not count the template instructions once None is deleted' do
      template = File.read(workspace.join('pull_request_template.md'))

      expect(disclosed?(template.sub(/^None\n/, ''))).to be(false)
      expect(disclosed?(template.sub(/^None\n/, "Enabled Layout/LineLength.\n"))).to be(true)
    end

    it 'asks for it when the files that enforce the rules change' do
      body = "## Style/security rule changes\n\nNone\n"
      %w[config/pre_commit.yml lib/ebwiki/pre_commit/runner.rb script/install-pre-commit
         lib/ebwiki/brakeman_gate.rb .github/workflows/ci.yml Rakefile].each do |path|
        expect(disclosed?(body, [path])).to be(false), path
      end
    end
  end

  describe 'rake pre_commit:static' do
    it 'runs without loading Rails' do
      with_pre_commit_repo do |root|
        FileUtils.cp(workspace.join('Rakefile'), File.join(root, 'Rakefile'))
        FileUtils.mkdir_p(File.join(root, 'lib'))
        FileUtils.cp_r(workspace.join('lib/ebwiki'), File.join(root, 'lib/ebwiki'))

        # There is no config/application here, so loading Rails would fail.
        output, status = Open3.capture2e('bundle', 'exec', 'rake', 'pre_commit:static', chdir: root)
        expect(status.success?).to be(true), output
      end
    end
  end

  describe 'the test fixture' do
    it "keeps a developer's global Git settings out" do
      Dir.mktmpdir('global-git-') do |dir|
        config = File.join(dir, 'gitconfig')
        File.write(config, "[core]\n\thooksPath = #{dir}\n")
        previous = ENV.fetch('GIT_CONFIG_GLOBAL', nil)
        ENV['GIT_CONFIG_GLOBAL'] = config
        begin
          with_pre_commit_repo do |root|
            expect(capture_git(root, 'config', '--get', 'core.hooksPath')).to eq('')
          end
          expect(ENV.fetch('GIT_CONFIG_GLOBAL')).to eq(config)
        ensure
          ENV['GIT_CONFIG_GLOBAL'] = previous
        end
      end
    end
  end
end
