# frozen_string_literal: true

require 'fileutils'
require_relative '../pre_commit_spec_helper'

RSpec.describe 'script/install-pre-commit' do
  it 'installs twice without error and preserves foreign hooks' do
    with_pre_commit_repo do |root|
      workspace = Pathname.new(File.expand_path('../..', __dir__))
      FileUtils.cp_r(workspace.join('lib'), File.join(root, 'lib'))
      FileUtils.mkdir_p(File.join(root, 'bin'))
      FileUtils.cp(workspace.join('bin/ebwiki-pre-commit'), File.join(root, 'bin/ebwiki-pre-commit'))
      FileUtils.mkdir_p(File.join(root, 'script'))
      FileUtils.cp(workspace.join('script/install-pre-commit'), File.join(root, 'script/install-pre-commit'))
      FileUtils.chmod(0o755, File.join(root, 'bin/ebwiki-pre-commit'))
      FileUtils.chmod(0o755, File.join(root, 'script/install-pre-commit'))
      install = File.join(root, 'script/install-pre-commit')
      hook = File.join(root, '.git/hooks/pre-commit')
      expect(system('bash', install, chdir: root)).to be(true)
      first = File.read(hook)
      expect(system('bash', install, chdir: root)).to be(true)
      expect(File.read(hook)).to eq(first)

      edited = "#{first}echo mine\n"
      File.write(hook, edited)
      expect(system('bash', install, chdir: root)).to be(false)
      expect(File.read(hook)).to eq(edited)

      File.write(hook, "#!/bin/sh\n/custom/\n")
      expect(system('bash', install, chdir: root)).to be(false)
      expect(File.read(hook)).to include('/custom/')
    end
  end

  it 'refuses a repository .bundle/config that would allow installing gems' do
    with_pre_commit_repo do |root|
      installer = File.expand_path('../../script/install-pre-commit', __dir__)
      expect(system('bash', installer, chdir: root)).to be(true)
      hook = File.join(root, '.git/hooks/pre-commit')
      FileUtils.mkdir_p(File.join(root, '.bundle'))
      config = File.join(root, '.bundle/config')

      ["BUNDLE_AUTO_INSTALL: \"true\"\n", "BUNDLE_FROZEN: \"false\"\n"].each do |line|
        File.write(config, "---\n#{line}")
        _out, err, status = Open3.capture3('bash', hook, chdir: root)
        expect(status.success?).to be(false)
        expect(err).to include('overrides the no-install settings')
      end

      File.write(config, "---\nBUNDLE_AUTO_INSTALL: \"false\"\nBUNDLE_FROZEN: \"true\"\n")
      _out, err, _status = Open3.capture3({ 'BUNDLE_APP_CONFIG' => nil }, 'bash', hook, chdir: root)
      expect(err).not_to include('overrides the no-install settings')
    end
  end
end
