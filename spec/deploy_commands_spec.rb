# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('lib/deploy_command_guard')

# Deploy commands run on every staging and production deploy. A seed, reset or
# sample-data step there silently changes real case data.
RSpec.describe 'deploy commands' do
  DeployCommandGuard::REQUIRED_SCAN_PATHS.each do |path|
    it "#{path} is present and has no seed, reset or sample-data step" do
      full = Rails.root.join(path)
      expect(File).to exist(full), "expected deploy guard file #{path} to exist"

      commands = DeployCommandGuard.deploy_commands_text(path)
      expect(commands).not_to match(DeployCommandGuard::FORBIDDEN)
    end
  end

  DeployCommandGuard::OPTIONAL_SCAN_PATHS.each do |path|
    it "#{path} has no seed, reset or sample-data step when present" do
      full = Rails.root.join(path)
      skip "#{path} not present" unless File.exist?(full)

      commands = DeployCommandGuard.deploy_commands_text(path)
      expect(commands).not_to match(DeployCommandGuard::FORBIDDEN)
    end
  end

  it 'protects staging and production from destructive database tasks' do
    expect(Rails.application.config.active_record.protected_environments).to include('production',
                                                                                     'staging')
  end
end
