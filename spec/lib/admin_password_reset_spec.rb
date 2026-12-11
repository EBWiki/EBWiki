# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AdminPasswordReset do # rubocop:disable Metrics/BlockLength
  let(:doppler_token) { 'dp.st.test-token' }
  let(:known_password) { 'a' * 32 }
  let(:secrets_client) do
    DopplerAccountsSecrets.new(token: doppler_token, project: 'ebwiki', config: 'stg_accounts')
  end

  before do
    allow(SecureRandom).to receive(:alphanumeric).with(32).and_return(known_password)
  end

  describe '.allowed_environment?' do
    it 'allows staging' do
      allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new('staging'))
      expect(described_class.allowed_environment?).to be(true)
    end

    it 'allows opt-in in development and test' do
      allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new('development'))
      ENV['ALLOW_ADMIN_PASSWORD_RESET'] = '1'
      expect(described_class.allowed_environment?).to be(true)
    ensure
      ENV.delete('ALLOW_ADMIN_PASSWORD_RESET')
    end

    it 'refuses production even when opt-in is set' do
      allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new('production'))
      ENV['ALLOW_ADMIN_PASSWORD_RESET'] = '1'
      expect(described_class.allowed_environment?).to be(false)
    ensure
      ENV.delete('ALLOW_ADMIN_PASSWORD_RESET')
    end
  end

  describe '#call' do # rubocop:disable Metrics/BlockLength
    let!(:admin) { create(:admin, email: 'admin@example.org') }

    before do
      allow(AdminPasswordReset).to receive(:allowed_environment?).and_return(true)
    end

    it 'writes to Doppler with the expected payload and updates the password' do
      request = nil
      stub_request(:post, DopplerAccountsSecrets::API_URI.to_s)
        .to_return do |req|
          request = req
          { status: 200, body: '{}' }
        end

      old_digest = admin.encrypted_password

      message = described_class.new(email: admin.email, secrets_client: secrets_client).call

      expect(message).to eq(
        'Saved admin login for admin@example.org to Doppler ebwiki / stg_accounts as ' \
        'STAGING_ADMIN_EMAIL and STAGING_ADMIN_PASSWORD.'
      )

      body = JSON.parse(request.body)
      expect(body).to eq(
        'project' => 'ebwiki',
        'config' => 'stg_accounts',
        'secrets' => {
          'STAGING_ADMIN_EMAIL' => 'admin@example.org',
          'STAGING_ADMIN_PASSWORD' => known_password
        }
      )
      expect(request.headers['Authorization']).to eq("Bearer #{doppler_token}")

      admin.reload
      expect(admin.encrypted_password).not_to eq(old_digest)
    end

    it 'authenticates with the new password and not the previous one' do
      stub_request(:post, DopplerAccountsSecrets::API_URI.to_s).to_return(status: 200, body: '{}')

      expect(admin.valid_password?('password')).to be(true)

      described_class.new(email: admin.email, secrets_client: secrets_client).call

      admin.reload
      expect(admin.valid_password?(known_password)).to be(true)
      expect(admin.valid_password?('password')).to be(false)
    end

    it 'unlocks the account when Devise lockable is enabled' do
      stub_request(:post, DopplerAccountsSecrets::API_URI.to_s).to_return(status: 200, body: '{}')

      allow(User).to receive(:find_by).with(email: admin.email).and_return(admin)
      allow(admin).to receive(:respond_to?).and_call_original
      allow(admin).to receive(:respond_to?).with(:unlock_access!).and_return(true)
      allow(admin).to receive(:access_locked?).and_return(true)
      expect(admin).to receive(:unlock_access!) do
        allow(admin).to receive(:access_locked?).and_return(false)
      end

      described_class.new(email: admin.email, secrets_client: secrets_client).call

      expect(admin.access_locked?).to be(false)
    end

    it 'confirms an unconfirmed admin before saving the password' do
      # rubocop:disable-next Rails/SkipsModelValidations -- need an unconfirmed admin without touching other fields
      admin.update_column(:confirmed_at, nil)

      stub_request(:post, DopplerAccountsSecrets::API_URI.to_s).to_return(status: 200, body: '{}')

      described_class.new(email: admin.email, secrets_client: secrets_client).call

      expect(admin.reload.confirmed_at).to be_present
    end

    it 'holds a Postgres advisory lock from the Doppler upload through the database save' do
      stub_request(:post, DopplerAccountsSecrets::API_URI.to_s).to_return(status: 200, body: '{}')
      connection = ActiveRecord::Base.connection
      lock_events = []
      allow(connection).to receive(:select_value).and_wrap_original do |method, sql, *args|
        lock_events << :lock if sql.include?('pg_advisory_lock')
        lock_events << :unlock if sql.include?('pg_advisory_unlock')
        method.call(sql, *args)
      end
      doppler_while_locked = nil
      original_write = secrets_client.method(:write_admin_login)
      allow(secrets_client).to receive(:write_admin_login) do |**kwargs|
        doppler_while_locked = lock_events == [:lock]
        original_write.call(**kwargs)
      end

      described_class.new(email: admin.email, secrets_client: secrets_client).call

      expect(lock_events).to eq(%i[lock unlock])
      expect(doppler_while_locked).to be(true)
    end

    it 'serializes concurrent resets so the database matches the last Doppler upload' do
      passwords = ['a' * 32, 'b' * 32]
      allow(SecureRandom).to receive(:alphanumeric).with(32).and_return(*passwords)

      last_doppler_password = nil
      stub_request(:post, DopplerAccountsSecrets::API_URI.to_s).to_return do |req|
        body = JSON.parse(req.body)
        last_doppler_password = body.dig('secrets', 'STAGING_ADMIN_PASSWORD')
        sleep 0.02
        { status: 200, body: '{}' }
      end

      threads = Array.new(2) do
        Thread.new { described_class.new(email: admin.email, secrets_client: secrets_client).call }
      end
      threads.each(&:join)

      admin.reload
      expect(admin.valid_password?(last_doppler_password)).to be(true)
    end

    it 'calls Doppler only when no database transaction is open' do
      stub_request(:post, DopplerAccountsSecrets::API_URI.to_s).to_return(status: 200, body: '{}')
      transaction_open_during_doppler = nil
      original_write = secrets_client.method(:write_admin_login)
      allow(secrets_client).to receive(:write_admin_login) do |**kwargs|
        transaction_open_during_doppler = ActiveRecord::Base.connection.transaction_open?
        original_write.call(**kwargs)
      end

      described_class.new(email: admin.email, secrets_client: secrets_client).call

      expect(transaction_open_during_doppler).to be(false)
    end

    it 'raises PostDopplerPersistenceError when the commit lock fails after Doppler' do
      stub_request(:post, DopplerAccountsSecrets::API_URI.to_s).to_return(status: 200, body: '{}')
      lock_calls = 0
      allow_any_instance_of(User).to receive(:with_lock).and_wrap_original do |method, *args, &blk|
        lock_calls += 1
        raise ActiveRecord::StatementInvalid, 'could not obtain lock' if lock_calls > 1

        method.call(*args, &blk)
      end

      expect do
        described_class.new(email: admin.email, secrets_client: secrets_client).call
      end.to raise_error(AdminPasswordReset::PostDopplerPersistenceError,
                         /Run users:reset_admin_password again/)

      expect(admin.reload.valid_password?('password')).to be(true)
    end

    it 'raises a post-doppler error when a non-database step fails after Doppler succeeds' do
      stub_request(:post, DopplerAccountsSecrets::API_URI.to_s).to_return(status: 200, body: '{}')
      allow_any_instance_of(User).to receive(:save!).and_raise(RuntimeError,
                                                               'unexpected persistence failure')

      expect do
        described_class.new(email: admin.email, secrets_client: secrets_client).call
      end.to raise_error(AdminPasswordReset::PostDopplerPersistenceError,
                         /Run users:reset_admin_password again/)

      expect(admin.reload.valid_password?('password')).to be(true)
    end

    it 'does not upload to Doppler when staged user changes fail validation' do
      # rubocop:disable-next Rails/SkipsModelValidations -- invalid name without triggering other side effects
      admin.update_column(:name, '')

      expect do
        described_class.new(email: admin.email, secrets_client: secrets_client).call
      end.to raise_error(AdminPasswordReset::Error, /Cannot reset password/)

      expect(WebMock).not_to have_requested(:post, DopplerAccountsSecrets::API_URI.to_s)
      expect(admin.reload.valid_password?('password')).to be(true)
    end

    it 'raises a rerun message when the database save fails after Doppler succeeds' do
      stub_request(:post, DopplerAccountsSecrets::API_URI.to_s).to_return(status: 200, body: '{}')

      locked = User.lock.find(admin.id)
      allow(User).to receive(:find_by).with(email: admin.email).and_return(locked)
      allow(locked).to receive(:save!).and_raise(ActiveRecord::StatementInvalid, 'PG::Error')

      expect do
        described_class.new(email: admin.email, secrets_client: secrets_client).call
      end.to raise_error(AdminPasswordReset::PostDopplerPersistenceError,
                         /Run users:reset_admin_password again/)

      expect(locked.reload.valid_password?('password')).to be(true)
    end

    it 'keeps PostDopplerPersistenceError when advisory unlock also fails' do
      stub_request(:post, DopplerAccountsSecrets::API_URI.to_s).to_return(status: 200, body: '{}')
      allow_any_instance_of(User).to receive(:save!).and_raise(ActiveRecord::StatementInvalid, 'PG::Error')
      connection = ActiveRecord::Base.connection
      unlock_sql = "SELECT pg_advisory_unlock(#{AdminPasswordReset::ADVISORY_LOCK_CLASS_ID}, " \
                   "#{AdminPasswordReset::ADVISORY_LOCK_OBJECT_ID})"
      allow(connection).to receive(:select_value).and_wrap_original do |method, sql, *args|
        if sql.include?('pg_advisory_unlock')
          raise ActiveRecord::StatementInvalid,
                'could not release advisory lock'
        end

        method.call(sql, *args)
      end
      expect(Rails.logger).to receive(:warn).with(/advisory unlock failed/)

      begin
        expect do
          described_class.new(email: admin.email, secrets_client: secrets_client).call
        end.to raise_error(AdminPasswordReset::PostDopplerPersistenceError,
                           /Run users:reset_admin_password again/)
      ensure
        begin
          allow(connection).to receive(:select_value).and_call_original
          connection.select_value(unlock_sql)
        rescue StandardError
          nil
        end
      end
    end

    it 'refuses when the environment is not allowed' do
      allow(AdminPasswordReset).to receive(:allowed_environment?).and_return(false)

      expect do
        described_class.new(email: admin.email, secrets_client: secrets_client).call
      end.to raise_error(AdminPasswordReset::EnvironmentNotAllowedError, /Refusing to reset/)
    end

    it 'refuses a unknown email' do
      expect do
        described_class.new(email: 'missing@example.org', secrets_client: secrets_client).call
      end.to raise_error(AdminPasswordReset::UserNotFoundError, /missing@example.org/)
    end

    it 'refuses a non-admin user' do
      user = create(:user, email: 'member@example.org')

      expect do
        described_class.new(email: user.email, secrets_client: secrets_client).call
      end.to raise_error(AdminPasswordReset::NotAdminError, /member@example.org/)
    end

    it 'refuses a blank email' do
      expect do
        described_class.new(email: '   ', secrets_client: secrets_client).call
      end.to raise_error(AdminPasswordReset::MissingEmailError, /Email is required/)
    end

    it 'refuses when the Doppler token is missing' do
      client = DopplerAccountsSecrets.new(token: nil)

      expect do
        described_class.new(email: admin.email, secrets_client: client).call
      end.to raise_error(DopplerAccountsSecrets::MissingTokenError, /DOPPLER_STG_ACCOUNTS_TOKEN/)
    end

    it 'leaves the old password when Doppler returns an error' do
      old_digest = admin.encrypted_password

      stub_request(:post, DopplerAccountsSecrets::API_URI.to_s)
        .to_return(status: 403, body: '{"messages":["forbidden"]}')

      expect do
        described_class.new(email: admin.email, secrets_client: secrets_client).call
      end.to raise_error(DopplerAccountsSecrets::ApiError, /HTTP 403/)

      expect(admin.reload.encrypted_password).to eq(old_digest)
    end
  end
end
