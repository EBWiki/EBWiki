# frozen_string_literal: true

require 'json'

RSpec.describe 'scripts/release-backup-gate.sh' do
  let(:revision) { '0123456789abcdef0123456789abcdef01234567' }
  let(:gate_env) do
    {
      'BACKUP_GATE_DATABASE' => 'railway',
      'RAILWAY_GIT_COMMIT_SHA' => revision,
      'RAILWAY_PROJECT_ID' => 'p1',
      'RAILWAY_ENVIRONMENT_ID' => 'e1',
      'BACKUP_EXPECTED_SERVICE_ID' => 'db1',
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

  it 'passes when the receipt for this commit and database is valid' do
    result = run_backup_gate(env: gate_env, receipt_json: made_up_receipt)

    expect(result[:success?]).to be(true)
    expect(result[:stderr]).to include('Backup gate passed')
  end

  it 'refuses when no receipt was uploaded for this commit' do
    result = run_backup_gate(env: gate_env)

    expect(result[:success?]).to be(false)
    expect(result[:stderr]).to include('could not fetch backup receipt')
  end

  it 'refuses a receipt from a failed backup' do
    result = run_backup_gate(env: gate_env, receipt_json: made_up_receipt(status: 'failed'))

    expect(result[:success?]).to be(false)
    expect(result[:stderr]).to include('backup status is failed')
  end

  it 'refuses a receipt for a database other than the one Rails will migrate' do
    result = run_backup_gate(env: gate_env.merge('BACKUP_GATE_DATABASE' => 'other'),
                             receipt_json: made_up_receipt)

    expect(result[:success?]).to be(false)
    expect(result[:stderr]).to include("receipt is for database 'railway', expected 'other'")
  end

  it 'refuses when an R2 read setting is missing' do
    result = run_backup_gate(env: gate_env.merge('BACKUP_RECEIPT_R2_BUCKET' => ''),
                             receipt_json: made_up_receipt)

    expect(result[:success?]).to be(false)
    expect(result[:stderr]).to include('BACKUP_RECEIPT_R2_BUCKET is not set')
  end

  it 'refuses when the task did not pass the target database' do
    result = run_backup_gate(env: gate_env.merge('BACKUP_GATE_DATABASE' => ''),
                             receipt_json: made_up_receipt)

    expect(result[:success?]).to be(false)
    expect(result[:stderr]).to include('BACKUP_GATE_DATABASE is not set')
  end
end
