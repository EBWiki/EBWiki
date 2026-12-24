# frozen_string_literal: true

require_relative '../../../lib/env_basic_auth'

RSpec.describe EnvBasicAuth::RequestHost do
  describe '.parse' do
    {
      'example.org' => 'example.org',
      'example.org:8080' => 'example.org',
      'example.org:' => 'example.org',
      ' Example.ORG ' => 'Example.ORG',
      '[::1]:3000' => '[::1]',
      '[2001:db8::1]' => '[2001:db8::1]',
      '::1' => '[::1]'
    }.each do |raw, expected|
      it "reads #{raw.inspect} as #{expected.inspect}" do
        expect(described_class.parse(raw)).to eq(expected)
      end
    end

    ['', '   ', nil, ':8080', 'evil.example/path', 'user@evil.example', '-bad.example', 'a b'].each do |raw|
      it "rejects #{raw.inspect}" do
        expect(described_class.parse(raw)).to be_nil
      end
    end
  end

  describe '.for' do
    it 'prefers the Host header' do
      expect(described_class.for('HTTP_HOST' => 'a.example', 'SERVER_NAME' => 'b.example')).to eq('a.example')
    end

    it 'falls back to SERVER_NAME when the Host header is empty' do
      expect(described_class.for('HTTP_HOST' => '', 'SERVER_NAME' => 'b.example')).to eq('b.example')
    end

    it 'never reads X-Forwarded-Host' do
      env = { 'HTTP_HOST' => 'a.example', 'HTTP_X_FORWARDED_HOST' => 'evil.example' }

      expect(described_class.for(env)).to eq('a.example')
    end

    it 'is nil when neither gives a usable host' do
      expect(described_class.for('HTTP_HOST' => '', 'SERVER_NAME' => '')).to be_nil
    end
  end
end
