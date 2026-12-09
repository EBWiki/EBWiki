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

  describe '#call' do # rubocop:disable Metrics/BlockLength
    let!(:admin) { create(:admin, email: 'admin@example.org') }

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
