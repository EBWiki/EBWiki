# frozen_string_literal: true

require 'json'

RSpec.describe 'release-tasks.sh' do
  describe 'when db:migrate fails' do
    it 'exits nonzero in production without running later tasks' do
      result = run_release_tasks(rails_env: 'production', migrate_exit: 1)

      expect(result[:success?]).to be(false)
      expect(result[:exitstatus]).to eq(1)
      expect(result[:invocations]).to eq(['rails db:migrate'])
    end

    it 'exits nonzero in staging without running staging:sample_content' do
      result = run_release_tasks(rails_env: 'staging', migrate_exit: 1, sample_exit: 0)

      expect(result[:success?]).to be(false)
      expect(result[:exitstatus]).to eq(1)
      expect(result[:invocations]).to eq(['rails db:abort_if_pending_migrations', 'rails db:migrate'])
      expect(result[:invocations]).not_to include('rails staging:sample_content')
    end
  end

  describe 'when db:migrate succeeds' do
    it 'exits zero in production without invoking staging-only tasks' do
      result = run_release_tasks(rails_env: 'production', migrate_exit: 0)

      expect(result[:success?]).to be(true)
      expect(result[:exitstatus]).to eq(0)
      expect(result[:invocations]).to eq(['rails db:migrate'])
    end

    it 'runs staging:sample_content in staging and exits zero' do
      result = run_release_tasks(rails_env: 'staging', migrate_exit: 0, sample_exit: 0)

      expect(result[:success?]).to be(true)
      expect(result[:exitstatus]).to eq(0)
      expect(result[:invocations]).to eq(
        ['rails db:abort_if_pending_migrations', 'rails db:migrate', 'rails staging:sample_content']
      )
    end
  end

  describe 'backup receipt gate in staging when migrations are pending' do
    let(:revision) { '0123456789abcdef0123456789abcdef01234567' }
    let(:gate_env) do
      {
        'RAILWAY_GIT_COMMIT_SHA' => revision,
        'RAILWAY_PROJECT_ID' => 'p1',
        'RAILWAY_ENVIRONMENT_ID' => 'e1',
        'BACKUP_EXPECTED_SERVICE_ID' => 'db1',
        'DATABASE_URL' => 'postgresql://user:secret@postgres.internal:5432/railway?sslmode=disable',
        'BACKUP_RECEIPT_R2_ENDPOINT' => 'https://r2.example',
        'BACKUP_RECEIPT_R2_BUCKET' => 'made-up-bucket',
        'BACKUP_RECEIPT_R2_ACCESS_KEY_ID' => 'made-up-key',
        'BACKUP_RECEIPT_R2_SECRET_ACCESS_KEY' => 'made-up-secret'
      }
    end

    def made_up_receipt(**overrides)
      {
        schema: 'ebwiki-backup-receipt/v1', status: 'complete', provider: 'railway',
        project_id: 'p1', environment_id: 'e1', service_id: 'db1', database: 'railway',
        candidate_revision: revision, previous_image: 'ebwiki/ebwiki:184',
        previous_schema_version: '20260428201731', created_at: Time.now.utc.iso8601,
        storage: {
          bucket: 'made-up-bucket', object_key: 'staging/db-snapshots/20261201T120000Z.dump',
          object_version: 'etag:0f1e2d3c', size_bytes: 2048, sha256: 'a' * 64,
          encryption: 'R2 default encryption at rest', retention_days: 30, access: 'operators only'
        },
        archive_check: { tool: 'pg_restore --list', ok: true, table_count: 12 }
      }.merge(overrides).to_json
    end

    it 'runs db:migrate when the receipt for this commit passes the gate' do
      result = run_release_tasks(rails_env: 'staging', pending: true,
                                 receipt_json: made_up_receipt, gate_env: gate_env)

      expect(result[:success?]).to be(true)
      expect(result[:stderr]).to include('Backup gate passed')
      expect(result[:invocations]).to eq(
        ['rails db:abort_if_pending_migrations', 'rails db:migrate', 'rails staging:sample_content']
      )
    end

    it 'refuses to migrate when no receipt was uploaded for this commit' do
      result = run_release_tasks(rails_env: 'staging', pending: true, gate_env: gate_env)

      expect(result[:success?]).to be(false)
      expect(result[:stderr]).to include('could not fetch backup receipt')
      expect(result[:invocations]).to eq(['rails db:abort_if_pending_migrations'])
    end

    it 'refuses to migrate when the receipt is from a failed backup' do
      result = run_release_tasks(rails_env: 'staging', pending: true,
                                 receipt_json: made_up_receipt(status: 'failed'), gate_env: gate_env)

      expect(result[:success?]).to be(false)
      expect(result[:stderr]).to include('backup status is failed')
      expect(result[:invocations]).not_to include('rails db:migrate')
    end

    it 'refuses to migrate when the receipt is for another database' do
      result = run_release_tasks(rails_env: 'staging', pending: true,
                                 receipt_json: made_up_receipt(database: 'other'), gate_env: gate_env)

      expect(result[:success?]).to be(false)
      expect(result[:stderr]).to include("receipt is for database 'other', expected 'railway'")
      expect(result[:invocations]).not_to include('rails db:migrate')
    end

    it 'refuses to migrate when the R2 read settings are missing' do
      result = run_release_tasks(rails_env: 'staging', pending: true, receipt_json: made_up_receipt,
                                 gate_env: gate_env.merge('BACKUP_RECEIPT_R2_BUCKET' => ''))

      expect(result[:success?]).to be(false)
      expect(result[:stderr]).to include('BACKUP_RECEIPT_R2_BUCKET is not set')
      expect(result[:invocations]).to eq(['rails db:abort_if_pending_migrations'])
    end
  end
end
