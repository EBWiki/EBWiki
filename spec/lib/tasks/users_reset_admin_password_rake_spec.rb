# frozen_string_literal: true

require 'rails_helper'

describe 'users:reset_admin_password' do # rubocop:disable Metrics/BlockLength
  include_context 'rake'

  let(:known_password) { 'b' * 32 }
  let(:doppler_token) { 'dp.st.rake-token' }

  let!(:admin) { create(:admin, email: 'admin@example.org') }

  around do |example|
    old_token = ENV.fetch('DOPPLER_STG_ACCOUNTS_TOKEN', nil)
    old_project = ENV.fetch('DOPPLER_ACCOUNTS_PROJECT', nil)
    old_config = ENV.fetch('DOPPLER_ACCOUNTS_CONFIG', nil)
    old_opt_in = ENV.fetch('ALLOW_ADMIN_PASSWORD_RESET', nil)
    ENV.delete('DOPPLER_ACCOUNTS_PROJECT')
    ENV.delete('DOPPLER_ACCOUNTS_CONFIG')
    ENV['DOPPLER_STG_ACCOUNTS_TOKEN'] = doppler_token
    ENV['ALLOW_ADMIN_PASSWORD_RESET'] = '1'
    example.run
  ensure
    ENV['DOPPLER_STG_ACCOUNTS_TOKEN'] = old_token
    if old_project
      ENV['DOPPLER_ACCOUNTS_PROJECT'] = old_project
    else
      ENV.delete('DOPPLER_ACCOUNTS_PROJECT')
    end
    if old_config
      ENV['DOPPLER_ACCOUNTS_CONFIG'] = old_config
    else
      ENV.delete('DOPPLER_ACCOUNTS_CONFIG')
    end
    if old_opt_in
      ENV['ALLOW_ADMIN_PASSWORD_RESET'] = old_opt_in
    else
      ENV.delete('ALLOW_ADMIN_PASSWORD_RESET')
    end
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

  it 'refuses to run in production even when opt-in is set' do
    allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new('production'))
    ENV['ALLOW_ADMIN_PASSWORD_RESET'] = '1'

    stderr = capture_stderr do
      expect { subject.invoke(admin.email) }.to raise_error(SystemExit) do |error|
        expect(error.status).to eq(1)
      end
    end

    expect(stderr).to include('Refusing to reset admin password')
    expect(stderr).to include('never in production')
    expect(WebMock).not_to have_requested(:post, DopplerAccountsSecrets::API_URI.to_s)
  end

  it 'prints usage and exits when the email is blank' do
    stderr = capture_stderr do
      expect { subject.invoke('') }.to raise_error(SystemExit) do |error|
        expect(error.status).to eq(1)
      end
    end

    expect(stderr).to include('Usage: bin/rails "users:reset_admin_password')
  end

  def capture_stdout
    original_stdout = $stdout
    $stdout = StringIO.new
    yield
    $stdout.string
  ensure
    $stdout = original_stdout
  end

  def capture_stderr
    original_stderr = $stderr
    $stderr = StringIO.new
    yield
    $stderr.string
  ensure
    $stderr = original_stderr
  end
end
