# frozen_string_literal: true

RSpec.describe 'release-tasks.sh' do
  context 'in production' do
    it 'runs db:migrate and exits zero when it succeeds' do
      result = run_release_tasks(rails_env: 'production', task_exit: 0)

      expect(result[:success?]).to be(true)
      expect(result[:invocations]).to eq(['rails db:migrate'])
    end

    it 'exits nonzero when db:migrate fails' do
      result = run_release_tasks(rails_env: 'production', task_exit: 1)

      expect(result[:success?]).to be(false)
      expect(result[:exitstatus]).to eq(1)
      expect(result[:invocations]).to eq(['rails db:migrate'])
    end
  end

  context 'in staging' do
    it 'runs migrations only through the backup gate task' do
      result = run_release_tasks(rails_env: 'staging', task_exit: 0)

      expect(result[:success?]).to be(true)
      expect(result[:invocations]).to eq(['rails staging:migrate_with_backup_gate'])
    end

    it 'exits nonzero when the gate task refuses or the migration fails' do
      result = run_release_tasks(rails_env: 'staging', task_exit: 1)

      expect(result[:success?]).to be(false)
      expect(result[:exitstatus]).to eq(1)
      expect(result[:invocations]).to eq(['rails staging:migrate_with_backup_gate'])
    end
  end
end
