# frozen_string_literal: true

require 'staging_migration_gate'

describe 'staging:migrate_with_backup_gate' do
  include_context 'rake'

  let(:task_path) { 'lib/tasks/staging_migrations' }
  let(:migrate_runs) { [] }

  before do
    Rake::Task.define_task('db:migrate') { migrate_runs << :migrated }
  end

  it 'does not run db:migrate when the test database has nothing pending' do
    expect { subject.invoke }.to output(/No pending migrations; db:migrate not run/).to_stdout
    expect(migrate_runs).to be_empty
  end

  it 'runs db:migrate once the backup gate accepts the receipt' do
    allow(StagingMigrationGate).to receive(:new).and_return(instance_double(StagingMigrationGate, run_migrations?: true))

    subject.invoke

    expect(migrate_runs).to eq([:migrated])
  end

  it 'stops without running db:migrate when the backup gate refuses' do
    gate = instance_double(StagingMigrationGate)
    allow(gate).to receive(:run_migrations?).and_raise(StagingMigrationGate::Refused, 'Backup gate refused: test')
    allow(StagingMigrationGate).to receive(:new).and_return(gate)

    expect { subject.invoke }.to raise_error(SystemExit).and output(/Backup gate refused: test/).to_stderr
    expect(migrate_runs).to be_empty
  end
end
