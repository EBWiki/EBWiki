# frozen_string_literal: true

require 'rails_helper'
require 'fog/aws'

RSpec.describe 'Case portrait CarrierWave on S3-compatible storage', type: :model do
  let(:sample_image) { Rails.root.join('app/assets/images/default-user-icon.png') }

  def with_fog_storage
    Fog.mock!
    CarrierWave::Storage::Fog.connection_cache.clear
    bucket = 'ebwiki-test-portraits'
    fog_credentials = {
      provider: 'AWS',
      aws_access_key_id: 'test-key',
      aws_secret_access_key: 'test-secret',
      region: 'auto',
      endpoint: 'https://example.r2.cloudflarestorage.com',
      path_style: true
    }

    allow(EBWiki::CarrierWaveStorage).to receive(:s3_compatible?).and_return(true)

    prior = CarrierWave.configure { |c| c }
    CarrierWave.configure do |config|
      config.storage = :fog
      config.fog_credentials = fog_credentials
      config.fog_directory = bucket
      config.fog_public = false
      config.fog_attributes = {}
      config.enable_processing = false
    end

    cw_credentials = CarrierWave::Uploader::Base.fog_credentials
    connection = CarrierWave::Storage::Fog.connection_cache[cw_credentials] ||= Fog::Storage.new(cw_credentials)
    connection.directories.create(key: bucket)
    yield bucket, connection
  ensure
    RSpec::Mocks.space.proxy_for(EBWiki::CarrierWaveStorage).reset
    CarrierWave::Storage::Fog.connection_cache.clear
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

  describe 'R2 object ACL headers' do
    before do
      @put_calls = []
      @copy_calls = []
      allow_any_instance_of(Fog::AWS::Storage::Mock).to receive(:put_object).and_wrap_original do |method, *args|
        @put_calls << args
        method.call(*args)
      end
      allow_any_instance_of(Fog::AWS::Storage::Mock).to receive(:copy_object).and_wrap_original do |method, *args|
        @copy_calls << args
        method.call(*args)
      end
    end

    it 'omits x-amz-acl on cache and final fog-aws PUTs for s3-compatible storage' do
      with_fog_storage do |_bucket, _connection|
        state = create(:state)
        this_case = Case.create!(
          title: 'ACL portrait case',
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
        this_case.avatar.store!

        expect(@put_calls).not_to be_empty
        @put_calls.each do |(_bucket_name, key, _data, opts)|
          expect(opts).not_to have_key('x-amz-acl')
          expect(key).to be_present
        end
        expect(@put_calls.map { |(_bucket_name, key, *_rest)| key }).to include(a_string_matching(%r{\Auploads/tmp/}))
        expect(@copy_calls).not_to be_empty
        @copy_calls.each do |(_src_bucket, _src_key, _dst_bucket, dst_key, opts)|
          expect(opts).not_to have_key('x-amz-acl')
          expect(dst_key).to match(%r{\Auploads/case/avatar/})
        end
      end
    end
  end
end