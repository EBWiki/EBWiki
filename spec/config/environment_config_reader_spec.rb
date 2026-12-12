# frozen_string_literal: true

require 'rails_helper'

RSpec.describe EnvironmentConfigReader do
  let(:fixture_dir) { Rails.root.join('tmp/environment_config_reader_spec') }
  let(:fixture_path) { fixture_dir.join('sample.rb') }
  let(:relative_path) { fixture_path.relative_path_from(Rails.root).to_s }

  def write_fixture(body)
    FileUtils.mkdir_p(fixture_dir)
    fixture_path.write(body)
  end

  after { FileUtils.rm_rf(fixture_dir) }

  it 'records nested assignments, including ones set to nil' do
    write_fixture(<<~RUBY)
      Rails.application.configure do
        config.log_level = :debug
        config.action_controller.asset_host = nil
        config.middleware.insert_before 0, Object
      end
    RUBY

    settings = described_class.read(relative_path)

    expect(settings.log_level).to eq(:debug)
    expect(settings.action_controller.assigned?(:asset_host)).to be(true)
    expect(settings.action_controller.asset_host).to be_nil
    expect(settings.assigned?(:never_set)).to be(false)
  end

  it 'sets ENV only while the file runs' do
    ENV['ENV_CONFIG_READER_SPEC'] = 'before'
    write_fixture(<<~RUBY)
      Rails.application.configure do
        config.seen = ENV.fetch('ENV_CONFIG_READER_SPEC', nil)
      end
    RUBY

    settings = described_class.read(relative_path, env: { 'ENV_CONFIG_READER_SPEC' => 'during' })

    expect(settings.seen).to eq('during')
    expect(ENV.fetch('ENV_CONFIG_READER_SPEC', nil)).to eq('before')
  ensure
    ENV.delete('ENV_CONFIG_READER_SPEC')
  end

  it 'leaves the running application and the real Bullet settings alone' do
    write_fixture(<<~RUBY)
      Rails.application.configure do
        config.log_level = :fatal
        Bullet.enable = true if defined?(Bullet)
      end
    RUBY

    expect { described_class.read(relative_path) }
      .not_to(change { [Rails.application.config.log_level, Bullet.enable?] })
  end

  it 'exposes legacy pool keys, so a staging file that still used them would fail' do
    write_fixture(<<~RUBY)
      Rails.application.configure do
        config.cache_store = :redis_cache_store, { url: 'redis://127.0.0.1:6379/1', pool_size: 2 }
      end
    RUBY

    cache_store = described_class.read(relative_path).cache_store

    expect(cache_store).not_to eq(
      [:redis_cache_store, { url: 'redis://127.0.0.1:6379/1', pool: { size: 2, timeout: 2 } }]
    )
    expect { ActiveSupport::Cache.lookup_store(*cache_store).write('k', 'v') }
      .to raise_error(ArgumentError, /unknown keywords?: :pool_size/)
  end
end
