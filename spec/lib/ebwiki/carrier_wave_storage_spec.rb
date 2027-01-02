# frozen_string_literal: true

require 'rails_helper'

RSpec.describe EBWiki::CarrierWaveStorage do
  def with_env(vars)
    prior = {}
    vars.each_key { |key| prior[key] = ENV.fetch(key, nil) }
    vars.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
    yield
  ensure
    prior.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end

  describe '.mode' do
    it 'uses file storage in test without credentials' do
      with_env(
        'STORAGE_ENDPOINT' => nil,
        'STORAGE_BUCKET' => nil,
        'STORAGE_ACCESS_KEY_ID' => nil,
        'STORAGE_SECRET_ACCESS_KEY' => nil,
        'AWS_ACCESS_KEY_ID' => nil,
        'AWS_SECRET_KEY_ID' => nil,
        'S3_BUCKET' => nil
      ) do
        expect(described_class.mode).to eq(described_class::MODE_FILE)
      end
    end

    it 'selects s3-compatible storage when an endpoint is set' do
      with_env(
        'STORAGE_ENDPOINT' => 'https://account.r2.cloudflarestorage.com',
        'STORAGE_BUCKET' => 'ebwiki-staging-case-uploads',
        'STORAGE_ACCESS_KEY_ID' => 'key',
        'STORAGE_SECRET_ACCESS_KEY' => 'secret'
      ) do
        allow(Rails.env).to receive(:local?).and_return(false)
        expect(described_class.mode).to eq(described_class::MODE_S3_COMPATIBLE)
        creds = described_class.fog_credentials
        expect(creds[:endpoint]).to include('r2.cloudflarestorage.com')
        expect(creds[:path_style]).to be(true)
        expect(creds[:region]).to eq('auto')
        expect(described_class.fog_attributes).to eq({})
        expect(described_class.fog_public?).to be(false)
      end
    end

    it 'honors an explicit STORAGE_REGION on S3-compatible storage' do
      with_env(
        'STORAGE_ENDPOINT' => 'https://account.r2.cloudflarestorage.com',
        'STORAGE_BUCKET' => 'ebwiki-staging-case-uploads',
        'STORAGE_ACCESS_KEY_ID' => 'key',
        'STORAGE_SECRET_ACCESS_KEY' => 'secret',
        'STORAGE_REGION' => 'eu-west-2'
      ) do
        expect(described_class.region).to eq('eu-west-2')
      end
    end

    it 'keeps legacy AWS S3 when endpoint is absent' do
      with_env(
        'STORAGE_ENDPOINT' => nil,
        'STORAGE_BUCKET' => nil,
        'AWS_ACCESS_KEY_ID' => 'key',
        'AWS_SECRET_KEY_ID' => 'secret',
        'S3_BUCKET' => 'blackopswiki'
      ) do
        allow(Rails.env).to receive(:local?).and_return(false)
        expect(described_class.mode).to eq(described_class::MODE_AWS_S3)
        expect(described_class.fog_credentials).not_to have_key(:endpoint)
        expect(described_class.fog_public?).to be(true)
        expect(described_class.fog_attributes).to be_nil
      end
    end
  end

  describe '.apply!' do
    it 'writes fog settings onto a CarrierWave config object' do
      config = Class.new do
        attr_accessor :storage, :fog_credentials, :fog_directory, :fog_public, :fog_attributes, :enable_processing
      end.new
      with_env(
        'STORAGE_ENDPOINT' => 'https://example.r2.cloudflarestorage.com',
        'STORAGE_BUCKET' => 'portraits',
        'STORAGE_ACCESS_KEY_ID' => 'id',
        'STORAGE_SECRET_ACCESS_KEY' => 'sec'
      ) do
        allow(described_class).to receive(:use_file_storage?).and_return(false)
        described_class.apply!(config)
        expect(config.storage).to eq(:fog)
        expect(config.fog_directory).to eq('portraits')
        expect(config.fog_attributes).to eq({})
        expect(config.fog_public).to be(false)
      end
    end
  end
end