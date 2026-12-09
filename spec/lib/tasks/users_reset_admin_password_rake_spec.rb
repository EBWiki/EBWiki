# frozen_string_literal: true

require 'rails_helper'

describe 'users:reset_admin_password' do
  include_context 'rake'

  let(:known_password) { 'b' * 32 }
  let(:doppler_token) { 'dp.st.rake-token' }

  let!(:admin) { create(:admin, email: 'admin@example.org') }

  around do |example|
    old_token = ENV.fetch('DOPPLER_STG_ACCOUNTS_TOKEN', nil)
    ENV['DOPPLER_STG_ACCOUNTS_TOKEN'] = doppler_token
    example.run
  ensure
    ENV['DOPPLER_STG_ACCOUNTS_TOKEN'] = old_token
  end

  before do
    allow(SecureRandom).to receive(:alphanumeric).with(32).and_return(known_password)
    stub_request(:post, DopplerAccountsSecrets::API_URI.to_s).to_return(status: 200, body: '{}')
  end

  it 'prints exactly one success line and never prints the password' do
    output = capture_stdout do
      subject.invoke(admin.email)
    end

    expect(output.chomp).to eq(
      'Saved admin login for admin@example.org to Doppler ebwiki / stg_accounts as ' \
      'STAGING_ADMIN_EMAIL and STAGING_ADMIN_PASSWORD.'
    )
    expect(output).not_to include(known_password)
    expect(output).not_to include(doppler_token)
  end

  def capture_stdout
    original_stdout = $stdout
    $stdout = StringIO.new
    yield
    $stdout.string
  ensure
    $stdout = original_stdout
  end
end
