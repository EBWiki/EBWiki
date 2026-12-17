# frozen_string_literal: true

require 'staging_migration_gate'

RSpec.describe StagingMigrationGate do
  let(:migration_context) { instance_double(ActiveRecord::MigrationContext, needs_migration?: pending) }
  let(:db_config) { instance_double(ActiveRecord::DatabaseConfigurations::UrlConfig, database: 'railway') }
  let(:pool) { double('pool', migration_context: migration_context, db_config: db_config) }
  let(:calls) { [] }
  let(:runner_result) { true }
  let(:runner) do
    lambda do |child_env, *command|
      calls << [child_env, command]
      runner_result
    end
  end
  let(:env) { {} }

  def gate
    described_class.new(pool: pool, env: env, runner: runner)
  end

  context 'when nothing is pending' do
    let(:pending) { false }

    it 'says db:migrate should not run and never calls the backup gate' do
      expect(gate.run_migrations?).to be(false)
      expect(calls).to be_empty
    end
  end

  context 'when migrations are pending' do
    let(:pending) { true }

    it 'runs the backup gate for the database Rails will migrate' do
      expect(gate.run_migrations?).to be(true)
      expect(calls).to eq([[{ 'BACKUP_GATE_DATABASE' => 'railway' }, ['bash', described_class::GATE_SCRIPT]]])
    end

    context 'when the backup gate refuses' do
      let(:runner_result) { false }

      it 'raises Refused' do
        expect { gate.run_migrations? }.to raise_error(described_class::Refused, /pending migrations not run/)
      end
    end

    context 'when BACKUP_EXPECTED_DATABASE names another database' do
      let(:env) { { 'BACKUP_EXPECTED_DATABASE' => 'other' } }

      it 'refuses before calling the backup gate' do
        expect { gate.run_migrations? }.to raise_error(described_class::Refused, /'other', but Rails will migrate 'railway'/)
        expect(calls).to be_empty
      end
    end

    context 'when BACKUP_EXPECTED_DATABASE agrees with Rails' do
      let(:env) { { 'BACKUP_EXPECTED_DATABASE' => 'railway' } }

      it 'runs the backup gate' do
        expect(gate.run_migrations?).to be(true)
      end
    end
  end

  describe 'target database from a real URL' do
    let(:pending) { true }

    it 'uses the database Rails resolves, where ?database= wins and the name is unescaped' do
      config = ActiveRecord::DatabaseConfigurations::UrlConfig.new(
        'staging', 'primary', 'postgresql://user:secret@db.internal:5432/railway?database=%65bwiki', {}
      )
      real_pool = double('pool', migration_context: migration_context, db_config: config)

      described_class.new(pool: real_pool, env: {}, runner: runner).run_migrations?

      expect(calls.first.first).to eq('BACKUP_GATE_DATABASE' => 'ebwiki')
    end
  end
end
