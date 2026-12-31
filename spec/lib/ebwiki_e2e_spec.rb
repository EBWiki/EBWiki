# frozen_string_literal: true

require 'rails_helper'
require 'open3'

RSpec.describe EbwikiE2e do
  def with_env(hash)
    saved = {}
    hash.each_key do |key|
      k = key.to_s
      saved[k] = ENV.fetch(k, :__missing__)
    end
    hash.each { |key, value| value.nil? ? ENV.delete(key.to_s) : ENV[key.to_s] = value }
    yield
  ensure
    saved.each do |key, value|
      value == :__missing__ ? ENV.delete(key) : ENV[key] = value
    end
  end

  describe '.maps_stub_enabled?' do
    it 'is false in production when EBWIKI_E2E is set' do
      with_env(EBWIKI_E2E: '1', RAILS_ENV: 'production') do
        expect(described_class.maps_stub_enabled?).to be false
      end
    end

    it 'is false in staging when EBWIKI_E2E is set' do
      with_env(EBWIKI_E2E: '1', RAILS_ENV: 'staging') do
        expect(described_class.maps_stub_enabled?).to be false
      end
    end

    it 'is true in development when EBWIKI_E2E is set' do
      with_env(EBWIKI_E2E: '1', RAILS_ENV: 'development') do
        expect(described_class.maps_stub_enabled?).to be true
      end
    end

    it 'is true in test when EBWIKI_E2E is set' do
      with_env(EBWIKI_E2E: '1', RAILS_ENV: 'test') do
        expect(described_class.maps_stub_enabled?).to be true
      end
    end

    it 'is false when the flag is unset' do
      with_env(EBWIKI_E2E: nil, RAILS_ENV: 'development') do
        expect(described_class.maps_stub_enabled?).to be false
      end
    end
  end

  describe 'production guard in source' do
    it 'gates the map initializer on maps_stub_enabled?' do
      body = Rails.root.join('config/initializers/ebwiki_e2e_maps.rb').read
      expect(body).to include('EbwikiE2e.maps_stub_enabled?')
      expect(body).to include('config.to_prepare')
      expect(body).not_to match(/return unless ENV\['EBWIKI_E2E'\] == '1'/)
    end

    it 'gates the /tiles route on maps_stub_enabled?' do
      body = Rails.root.join('config/routes.rb').read
      expect(body).to include('if EbwikiE2e.maps_stub_enabled?')
    end
  end

  describe '.rails_env_from_argv' do
    it 'reads -e from a server command' do
      expect(described_class.rails_env_from_argv(%w[server -e production])).to eq('production')
    end
  end

  describe 'e2e/rails.rb entrypoint' do
    it 'honours server -e when choosing the guard env' do
      body = Rails.root.join('e2e/rails.rb').read
      expect(body).to include('rails_env_name(argv: ARGV)')
    end

    it 'refuses to boot in production' do
      stdout, status = Open3.capture2e(
        { 'RAILS_ENV' => 'production' },
        'ruby', Rails.root.join('e2e/rails.rb').to_s, 'server'
      )
      expect(status.exitstatus).not_to eq(0)
      expect(stdout).to include('refuses to run in production')
    end

  end
end
