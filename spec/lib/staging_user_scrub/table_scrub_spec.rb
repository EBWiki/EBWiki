# frozen_string_literal: true

require 'rails_helper'
require 'staging_user_scrub'

RSpec.describe StagingUserScrub::TableScrub do
  let(:versions) do
    Class.new(ApplicationRecord) { self.table_name = 'versions' }
  end

  it 'overwrites the listed columns on every row and reports nothing left' do
    versions.create!(item_type: 'Case', item_id: 1, event: 'update', ip: '198.51.100.4')
    versions.create!(item_type: 'Case', item_id: 2, event: 'update', ip: nil)
    scrub = described_class.new(table: 'versions', label: 'edit-history IPs', values: { ip: nil })

    ids = versions.ids
    expect(scrub.leftover).to eq(1)
    scrub.call

    expect(versions.ids).to match_array(ids)
    expect(versions.where.not(ip: nil).count).to eq(0)
    expect(scrub.leftover).to eq(0)
  end

  it 'counts any value other than the replacement, NULL included, and replaces them all' do
    versions.create!(item_type: 'Case', item_id: 1, event: 'update', comment: 'kept')
    versions.create!(item_type: 'Case', item_id: 2, event: 'update', comment: nil)
    versions.create!(item_type: 'Case', item_id: 3, event: 'update', comment: '')
    scrub = described_class.new(table: 'versions', label: 'comments', values: { comment: '' })

    expect(scrub.leftover).to eq(2)
    scrub.call

    expect(versions.pluck(:comment)).to contain_exactly('', '', '')
    expect(scrub.leftover).to eq(0)
  end

  it 'refuses to write outside staging and test, even when called directly' do
    row = versions.create!(item_type: 'Case', item_id: 1, event: 'update', ip: '198.51.100.4')
    scrub = described_class.new(table: 'versions', label: 'edit-history IPs', values: { ip: nil })
    allow(Rails).to receive(:env).and_return(ActiveSupport::EnvironmentInquirer.new('production'))

    expect { scrub.call }.to raise_error(StagingUserScrub::RefusedError, /production/)
    expect(row.reload.ip.to_s).to eq('198.51.100.4')
  end

  it 'skips a table this database does not have' do
    scrub = described_class.new(table: 'no_such_table', label: 'missing', values: { ip: nil })

    expect { scrub.call }.not_to raise_error
    expect(scrub.leftover).to eq(0)
  end

  context 'when Rails is running in staging' do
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

    before do
      allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new('staging'))
      target = StagingUserScrub.active_database_target(ApplicationRecord.connection)
      ENV['STAGING_EXPECTED_POSTGRES_DB'] = target[:db]
      ENV['STAGING_EXPECTED_POSTGRES_HOST'] = target[:host]
      ENV['STAGING_EXPECTED_POSTGRES_PORT'] = nil
      ENV['PGHOSTADDR'] = nil
      ENV['PGSERVICE'] = nil
    end

    [nil, '', '   ', 'a-different-database'].each do |expected|
      it "refuses direct table scrub when the configured database is #{expected.inspect}" do
        ENV['STAGING_EXPECTED_POSTGRES_DB'] = expected
        row = versions.create!(item_type: 'Case', item_id: 1, event: 'update', ip: '198.51.100.4')
        scrub = described_class.new(table: 'versions', label: 'edit-history IPs',
                                    values: { ip: nil })

        expect { scrub.call }.to raise_error(StagingUserScrub::RefusedError, /staging database/)
        expect(row.reload.ip.to_s).to eq('198.51.100.4')
      end
    end

    [nil, '', '   ', 'other-server.example.internal'].each do |expected_host|
      it "refuses direct table scrub when the configured host is #{expected_host.inspect}" do
        ENV['STAGING_EXPECTED_POSTGRES_HOST'] = expected_host
        row = versions.create!(item_type: 'Case', item_id: 1, event: 'update', ip: '198.51.100.4')
        scrub = described_class.new(table: 'versions', label: 'edit-history IPs',
                                    values: { ip: nil })

        expect { scrub.call }.to raise_error(StagingUserScrub::RefusedError, /staging database/)
        expect(row.reload.ip.to_s).to eq('198.51.100.4')
      end
    end

    it 'refuses direct table scrub on a same-name database on a different server before any writes' do
      allow(StagingUserScrub::TargetGuard).to receive(:active_target).and_return(
        host: 'prod-db.example.internal',
        db: ApplicationRecord.connection.current_database,
        port: '5432'
      )
      ENV['STAGING_EXPECTED_POSTGRES_DB'] = ApplicationRecord.connection.current_database
      ENV['STAGING_EXPECTED_POSTGRES_HOST'] = 'staging-db.example.internal'
      row = versions.create!(item_type: 'Case', item_id: 1, event: 'update', ip: '198.51.100.4')
      scrub = described_class.new(table: 'versions', label: 'edit-history IPs',
                                  values: { ip: nil })

      expect { scrub.call }.to raise_error(StagingUserScrub::RefusedError, /prod-db\.example\.internal/)
      expect(row.reload.ip.to_s).to eq('198.51.100.4')
    end

    it 'allows direct table scrub on the configured staging server and database' do
      row = versions.create!(item_type: 'Case', item_id: 1, event: 'update', ip: '198.51.100.4')
      scrub = described_class.new(table: 'versions', label: 'edit-history IPs',
                                  values: { ip: nil })

      scrub.call
      expect(row.reload.ip).to be_nil
    end
  end
end
