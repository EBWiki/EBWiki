# frozen_string_literal: true

require 'rails_helper'
require 'fog/aws'

RSpec.describe 'R2 portrait uploads without x-amz-acl' do
  let(:sample_image) { Rails.root.join('app/assets/images/default-user-icon.png') }

  def with_fog_r2
    Fog.mock!
    bucket = 'ebwiki-test-acl'
    connection = Fog::Storage.new(
      provider: 'AWS',
      aws_access_key_id: 'key',
      aws_secret_access_key: 'secret',
      region: 'auto',
      endpoint: 'https://example.r2.cloudflarestorage.com',
      path_style: true
    )
    connection.directories.create(key: bucket)

    CarrierWave.configure { |c| c }
    CarrierWave.configure do |config|
      config.storage = :fog
      config.fog_credentials = {
        provider: 'AWS',
        aws_access_key_id: 'key',
        aws_secret_access_key: 'secret',
        region: 'auto',
        endpoint: 'https://example.r2.cloudflarestorage.com',
        path_style: true
      }
      config.fog_directory = bucket
      config.fog_public = false
      config.fog_attributes = {}
      config.enable_processing = false
    end

    put_calls = []
    copy_calls = []
    allow_any_instance_of(Fog::AWS::Storage::Mock).to receive(:put_object).and_wrap_original do |method, *args|
      put_calls << args
      method.call(*args)
    end
    allow_any_instance_of(Fog::AWS::Storage::Mock).to receive(:copy_object).and_wrap_original do |method, *args|
      copy_calls << args
      method.call(*args)
    end

    allow(EBWiki::CarrierWaveStorage).to receive(:s3_compatible?).and_return(true)
    EBWiki::CarrierWaveR2AclInstall.apply!

    yield put_calls, copy_calls, bucket
  ensure
    CarrierWave.configure do |config|
      EBWiki::CarrierWaveStorage.apply!(config)
    end
    Fog::Mock.reset
  end

  it 'omits x-amz-acl on cache and final fog-aws PUTs for s3-compatible storage' do
    with_fog_r2 do |put_calls, copy_calls, _bucket|
      state = create(:state)
      this_case = Case.create!(
        title: 'ACL case',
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

      expect(put_calls).not_to be_empty
      put_calls.each do |(_bucket, key, _data, opts)|
        expect(opts).not_to have_key('x-amz-acl')
        expect(key).to be_present
      end
      object_keys = put_calls.map { |(_bucket, key, *_rest)| key }
      expect(object_keys).to include(a_string_matching(%r{\Auploads/tmp/}))
      copy_calls.each do |(_src_bucket, _src_key, _dst_bucket, dst_key, opts)|
        expect(opts).not_to have_key('x-amz-acl')
        expect(dst_key).to match(%r{\Auploads/case/avatar/})
      end
      expect(copy_calls).not_to be_empty
    end
  end
end
