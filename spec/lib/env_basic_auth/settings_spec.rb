# frozen_string_literal: true

require_relative '../../../lib/env_basic_auth'

RSpec.describe EnvBasicAuth::Settings do
  describe '.from_env' do
    it 'is disabled when BASIC_AUTH_ENABLED is missing' do
      settings = described_class.from_env({ 'BASIC_AUTH_USERNAME' => 'u',
                                            'BASIC_AUTH_PASSWORD' => 'p' })

      expect(settings).not_to be_enabled
    end

    %w[1 true TRUE yes on].each do |value|
      it "is enabled when BASIC_AUTH_ENABLED is #{value.inspect}" do
        expect(described_class.from_env({ 'BASIC_AUTH_ENABLED' => value })).to be_enabled
      end
    end

    %w[0 false no off].push('').each do |value|
      it "is disabled when BASIC_AUTH_ENABLED is #{value.inspect}" do
        expect(described_class.from_env({ 'BASIC_AUTH_ENABLED' => value })).not_to be_enabled
      end
    end

    it 'reads the username, password and realm' do
      settings = described_class.from_env(
        { 'BASIC_AUTH_ENABLED' => 'true', 'BASIC_AUTH_USERNAME' => 'reviewer',
          'BASIC_AUTH_PASSWORD' => 'secret', 'BASIC_AUTH_REALM' => 'Preview' }
      )

      expect([settings.username, settings.password,
              settings.realm]).to eq(%w[reviewer secret Preview])
    end

    it 'supports another prefix' do
      settings = described_class.from_env({ 'PREVIEW_AUTH_ENABLED' => 'on' },
                                          prefix: 'PREVIEW_AUTH')

      expect(settings).to be_enabled
    end
  end

  it 'drops characters that would break the quoted realm' do
    settings = described_class.new(enabled: true, realm: "My \"Preview\"\\\r\n")

    expect(settings.realm).to eq('My Preview')
  end

  it 'falls back to the default realm' do
    expect(described_class.new(enabled: true, realm: '  ').realm).to eq('EBWiki')
  end

  it 'treats blank credentials as not configured' do
    expect(described_class.new(enabled: true, username: ' ',
                               password: 'p')).not_to be_credentials_configured
    expect(described_class.new(enabled: true, username: 'u',
                               password: '')).not_to be_credentials_configured
    expect(described_class.new(enabled: true, username: 'u',
                               password: 'p')).to be_credentials_configured
  end

  it 'exempts only GET and HEAD on the health check path by default' do
    settings = described_class.new(enabled: true)

    %w[GET HEAD].each do |method|
      expect(settings.exempt?('/up', method)).to be(true)
    end
  end

  it 'does not exempt other methods or paths' do
    settings = described_class.new(enabled: true)

    %w[POST PUT DELETE PATCH].each do |method|
      expect(settings.exempt?('/up', method)).to be(false)
    end
    expect(settings.exempt?('/cases', 'GET')).to be(false)
  end

  it 'is frozen' do
    expect(described_class.disabled).to be_frozen
  end
end
