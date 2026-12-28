# frozen_string_literal: true

require 'rails_helper'
require 'staging_user_scrub'

RSpec.describe StagingUserScrub::TargetGuard do
  let(:env_keys) do
    %w[STAGING_EXPECTED_POSTGRES_DB STAGING_EXPECTED_POSTGRES_HOST
       STAGING_EXPECTED_POSTGRES_PORT PGHOSTADDR PGSERVICE]
  end

  around do |example|
    previous = env_keys.to_h { |key| [key, ENV.fetch(key, nil)] }
    example.run
  ensure
    previous.each { |key, value| ENV[key] = value }
  end

  def fake_connection(db: 'ebwiki', host: 'staging-db.example.internal', port: 5432,
                      conninfo: {}, config: {}, raw_present: true)
    raw = if raw_present
            double('PG::Connection', host: host, port: port, conninfo_hash: conninfo)
          end
    db_config = double('DbConfig', host: 'staging-db.example.internal', configuration_hash: config)
    pool = double('Pool', db_config: db_config)
    double('Connection', current_database: db, raw_connection: raw, pool: pool)
  end

  before do
    ENV['STAGING_EXPECTED_POSTGRES_DB'] = 'ebwiki'
    ENV['STAGING_EXPECTED_POSTGRES_HOST'] = 'staging-db.example.internal'
    ENV['STAGING_EXPECTED_POSTGRES_PORT'] = nil
    ENV['PGHOSTADDR'] = nil
    ENV['PGSERVICE'] = nil
  end

  it 'allows when connected host and exact database name match with no address override' do
    expect { described_class.verify!(connection: fake_connection) }.not_to raise_error
  end

  it 'allows the hostaddr that ruby-pg fills in after resolving the host name' do
    conn = fake_connection(conninfo: { hostaddr: '203.0.113.10' })
    expect { described_class.verify!(connection: conn) }.not_to raise_error
  end

  it 'refuses when the server-reported database name differs by whitespace or case' do
    ['ebwiki ', ' ebwiki', 'EBWiki'].each do |reported_db|
      conn = fake_connection(db: reported_db)
      expect { described_class.verify!(connection: conn) }
        .to raise_error(StagingUserScrub::RefusedError)
    end
  end

  it 'refuses a Unix socket connection even when the expected value looks the same' do
    ENV['STAGING_EXPECTED_POSTGRES_HOST'] = '/run/pg/staging'
    ['/run/pg/staging', '/run/pg/Staging', '@pg-staging'].each do |socket|
      conn = fake_connection(host: socket)
      expect { described_class.verify!(connection: conn) }
        .to raise_error(StagingUserScrub::RefusedError, /Unix socket/)
    end
  end

  it 'refuses when the live raw connection cannot report the connected host' do
    conn = fake_connection(raw_present: false)
    expect { described_class.verify!(connection: conn) }
      .to raise_error(StagingUserScrub::RefusedError)
  end

  it 'refuses when database config includes a hostaddr override' do
    conn = fake_connection(config: { hostaddr: '203.0.113.99' })
    expect { described_class.verify!(connection: conn) }
      .to raise_error(StagingUserScrub::RefusedError, /address override/)
  end

  it 'refuses when PGHOSTADDR is set in the environment' do
    ENV['PGHOSTADDR'] = '203.0.113.99'
    expect { described_class.verify!(connection: fake_connection) }
      .to raise_error(StagingUserScrub::RefusedError, /address override/)
  end

  it 'refuses when a PostgreSQL service override is configured' do
    conn = fake_connection(conninfo: { service: 'production' })
    expect { described_class.verify!(connection: conn) }
      .to raise_error(StagingUserScrub::RefusedError, /address override/)
  end
end
