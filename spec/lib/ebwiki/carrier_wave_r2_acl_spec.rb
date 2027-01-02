# frozen_string_literal: true

require 'rails_helper'
require 'excon'

RSpec.describe 'R2 portrait uploads without x-amz-acl' do
  let(:sample_image) { Rails.root.join('app/assets/images/default-user-icon.png') }

  it 'omits x-amz-acl on fog-aws PUT for s3-compatible storage' do
    Fog.mock!
    captured_headers = {}
    Excon.stub({ method: :put }) do |request|
      captured_headers.merge!(request.headers)
      { status: 200, body: '', headers: { 'ETag' => '"1"' } }
    end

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

    with_env(
      'STORAGE_ENDPOINT' => 'https://example.r2.cloudflarestorage.com',
      'STORAGE_BUCKET' => bucket,
      'STORAGE_ACCESS_KEY_ID' => 'key',
      'STORAGE_SECRET_ACCESS_KEY' => 'secret'
    ) do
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
    end

    expect(captured_headers['x-amz-acl']).to be_nil
  ensure
    Excon.stubs.clear
    Fog::Mock.reset
    CarrierWave.configure { |config| EBWiki::CarrierWaveStorage.apply!(config) }
  end

  def with_env(vars)
    prior = {}
    vars.each_key { |key| prior[key] = ENV.fetch(key, nil) }
    vars.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
    yield
  ensure
    prior.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end
end