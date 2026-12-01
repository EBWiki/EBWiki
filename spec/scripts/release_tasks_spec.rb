# frozen_string_literal: true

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
      expect(result[:invocations]).to eq(['rails db:migrate'])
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

    it 'exits zero in staging without running staging:sample_content' do
      result = run_release_tasks(rails_env: 'staging', migrate_exit: 0, sample_exit: 0)

      expect(result[:success?]).to be(true)
      expect(result[:exitstatus]).to eq(0)
      expect(result[:invocations]).to eq(['rails db:migrate'])
      expect(result[:invocations]).not_to include('rails staging:sample_content')
    end
  end
end
