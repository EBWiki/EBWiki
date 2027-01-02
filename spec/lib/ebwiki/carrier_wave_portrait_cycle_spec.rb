# frozen_string_literal: true

require 'rails_helper'
require 'fog/aws'

RSpec.describe 'Case portrait CarrierWave on S3-compatible storage', type: :model do
  let(:sample_image) { Rails.root.join('app/assets/images/default-user-icon.png') }

  def with_fog_storage
    Fog.mock!
    bucket = 'ebwiki-test-portraits'
    connection = Fog::Storage.new(
      provider: 'AWS',
      aws_access_key_id: 'test-key',
      aws_secret_access_key: 'test-secret',
      region: 'auto',
      endpoint: 'https://example.r2.cloudflarestorage.com',
      path_style: true
    )
    connection.directories.create(key: bucket)

    prior = CarrierWave.configure { |c| c }
    CarrierWave.configure do |config|
      config.storage = :fog
      config.fog_credentials = {
        provider: 'AWS',
        aws_access_key_id: 'test-key',
        aws_secret_access_key: 'test-secret',
        region: 'auto',
        endpoint: 'https://example.r2.cloudflarestorage.com',
        path_style: true
      }
      config.fog_directory = bucket
      config.fog_public = false
      config.fog_attributes = {}
      config.enable_processing = false
    end
    yield bucket, connection
  ensure
    CarrierWave.configure do |config|
      EBWiki::CarrierWaveStorage.apply!(config)
    end
    Fog::Mock.reset
  end

  it 'uploads, serves a URL, replaces, and deletes portrait objects' do
    with_fog_storage do |bucket, connection|
      state = create(:state)
      this_case = Case.create!(
        title: 'Fog portrait case',
        overview: 'Overview',
        city: 'Albany',
        date: Date.current,
        state: state,
        summary: 'Summary',
        blurb: 'Blurb',
        video_url: 'https://example.com'
      )
      this_case.avatar = File.open(sample_image)
      this_case.save!

      expect(this_case.avatar.url).to be_present
      keys = connection.directories.get(bucket).files.map(&:key)
      expect(keys).to include("uploads/case/avatar/#{this_case.id}/default-user-icon.png")

      this_case.avatar = File.open(sample_image)
      this_case.save!
      this_case.remove_avatar!
      this_case.save!

      remaining = connection.directories.get(bucket).files.map(&:key)
      expect(remaining).not_to include("uploads/case/avatar/#{this_case.id}/default-user-icon.png")
    end
  end
end