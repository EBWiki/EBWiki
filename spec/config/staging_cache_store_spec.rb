# frozen_string_literal: true

require 'rails_helper'

# These examples read the real config/environments/staging.rb in this process
# (see spec/support/environment_config_reader.rb) instead of matching its text
# or booting a second Rails process. A full staging boot is still exercised by
# spec/requests/staging_asset_host_spec.rb.
RSpec.describe 'Staging cache store configuration' do
  # The round trip writes a key. Use the local test service, never the app's Redis URL.
  let(:redis_url) { 'redis://127.0.0.1:6379/1' }
  let(:staging) do
    EnvironmentConfigReader.read('config/environments/staging.rb',
                                 env: { 'REDIS_URL' => redis_url, 'ASSET_HOST' => nil })
  end

  around do |example|
    WebMock.allow_net_connect!
    example.run
  ensure
    WebMock.disable_net_connect!
  end

  it 'runs the main RSpec process in the test environment, not staging' do
    expect(Rails.env).to eq('test')
    expect(Rails.cache).to be_a(ActiveSupport::Cache::NullStore)
  end

  it 'configures a Redis cache store with the Rails 8 pool options' do
    expect(staging.cache_store).to eq(
      [:redis_cache_store, { url: redis_url, pool: { size: 2, timeout: 2 } }]
    )
  end

  it 'writes and reads one value through the cache store staging configures' do
    store = ActiveSupport::Cache.lookup_store(*staging.cache_store)
    key = "staging_cache_smoke_#{SecureRandom.hex(8)}"

    expect(store.write(key, 'ok', expires_in: 60.seconds)).to be_truthy
    expect(store.read(key)).to eq('ok')
  ensure
    store&.delete(key)
  end

  it 'leaves the asset host unset unless ASSET_HOST is set' do
    expect(staging.action_controller.assigned?(:asset_host)).to be(true)
    expect(staging.action_controller.asset_host).to be_nil

    with_host = EnvironmentConfigReader.read(
      'config/environments/staging.rb',
      env: { 'REDIS_URL' => redis_url, 'ASSET_HOST' => 'https://assets.example.test' }
    )
    expect(with_host.action_controller.asset_host).to eq('https://assets.example.test')
  end

  it 'rejects legacy pool_size and pool_timeout keywords on redis_cache_store' do
    expect do
      ActiveSupport::Cache.lookup_store(
        :redis_cache_store,
        url: redis_url,
        pool_size: 2,
        pool_timeout: 2
      ).write('legacy_pool_keys', 'value')
    end.to raise_error(ArgumentError, /unknown keywords: :pool_size, :pool_timeout/)
  end
end
