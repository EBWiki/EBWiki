# frozen_string_literal: true

require 'rails_helper'
require 'erb'

# newrelic_rpm 7.x loads this file with ERB and then YAML.load. Under Psych 4,
# YAML.load is YAML.safe_load, which rejects aliases. If loading fails, the agent logs
# "Failed to read or parse configuration file" and ignores the whole file.
RSpec.describe 'config/newrelic.yml' do
  subject(:config) { YAML.safe_load(ERB.new(source).result) }

  let(:source) { Rails.root.join('config/newrelic.yml').read }

  it 'loads with a safe YAML load, the way the 7.x agent reads it under Psych 4' do
    expect { config }.not_to raise_error
  end

  it 'uses no YAML anchors, aliases or merge keys' do
    expect(source).not_to match(/^\s*<<:|:\s*[&*]\w/)
  end

  it 'names the app per environment' do
    expect(config.transform_values { |settings| settings['app_name'] }).to eq(
      'development' => 'EBWiki (Development)',
      'test' => 'EBWiki',
      'staging' => 'EBWiki (Staging)',
      'production' => 'EBWiki'
    )
  end

  it 'keeps the license key and log level in every environment' do
    config.each_value do |settings|
      expect(settings).to include(
        'license_key' => "ENV['NEW_RELIC_LICENSE_KEY']",
        'log_level' => 'info'
      )
    end
  end

  it 'keeps the environment-specific switches' do
    expect(config['development']).to include('developer_mode' => true)
    expect(config['test']).to include('monitor_mode' => false)
    expect(config['staging'].keys).to contain_exactly('license_key', 'app_name', 'log_level')
    expect(config['production'].keys).to contain_exactly('license_key', 'app_name', 'log_level')
  end
end
