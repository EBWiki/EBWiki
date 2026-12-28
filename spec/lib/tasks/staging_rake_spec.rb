# frozen_string_literal: true

describe 'staging:scrub_users' do
  include_context 'rake'

  let!(:user) { create(:user, email: 'family@example.com') }

  it 'scrubs users and prints the clean report' do
    expect { subject.invoke }.to output(/real emails: 0, usable password hashes: 0/).to_stdout

    expect(user.reload.email).to eq("user-#{user.id}@example.invalid")
  end

  it 'exits with the refusal message outside staging and test' do
    allow(Rails).to receive(:env).and_return(ActiveSupport::EnvironmentInquirer.new('production'))

    expect { subject.invoke }
      .to raise_error(SystemExit) { |error| expect(error.status).to eq(1) }
      .and output(/Refusing to scrub users in production/).to_stderr
    expect(user.reload.email).to eq('family@example.com')
  end
end

describe 'staging:scrub_users_check' do
  include_context 'rake'

  let!(:user) { create(:user, email: 'family@example.com') }

  it 'exits non-zero when personal data remains and changes nothing' do
    expect { subject.invoke }
      .to raise_error(SystemExit) { |error| expect(error.status).to eq(1) }
      .and output(/real emails: 1/).to_stdout
      .and output(/Personal data found/).to_stderr
    expect(user.reload.email).to eq('family@example.com')
  end

  it 'exits non-zero when only a table outside users still holds personal data' do
    StagingUserScrub.new(other_tables: []).call
    versions = Class.new(ApplicationRecord) { self.table_name = 'versions' }
    versions.create!(item_type: 'Case', item_id: 1, event: 'update', ip: '198.51.100.4')

    expect { subject.invoke }
      .to raise_error(SystemExit) { |error| expect(error.status).to eq(1) }
      .and output(/real emails: 0.*edit-history IPs: 1/).to_stdout
      .and output(/Personal data found/).to_stderr
    expect(versions.first.ip).to eq('198.51.100.4')
  end

  it 'refuses to check outside staging and test' do
    allow(Rails).to receive(:env).and_return(ActiveSupport::EnvironmentInquirer.new('production'))

    expect { subject.invoke }
      .to raise_error(SystemExit) { |error| expect(error.status).to eq(1) }
      .and output(/Refusing to scrub users in production/).to_stderr
  end

  it 'passes after a scrub' do
    StagingUserScrub.new.call

    expect { subject.invoke }.to output(/real emails: 0/).to_stdout
  end
end

describe 'staging:scrub_users_check' do
  include_context 'rake'

  it 'refuses to check an unexpected staging database' do
    keys = %w[STAGING_EXPECTED_POSTGRES_DB STAGING_EXPECTED_POSTGRES_HOST
              STAGING_EXPECTED_POSTGRES_PORT PGHOSTADDR PGSERVICE]
    previous = keys.index_with { |key| ENV.fetch(key, nil) }
    target = StagingUserScrub.active_database_target(User.connection)
    keys.each { |key| ENV[key] = nil }
    ENV['STAGING_EXPECTED_POSTGRES_HOST'] = target[:host]
    ENV['STAGING_EXPECTED_POSTGRES_DB'] = 'a-different-database'
    allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new('staging'))

    expect { subject.invoke }
      .to raise_error(SystemExit) { |error| expect(error.status).to eq(1) }
      .and output(/staging database/).to_stderr
  ensure
    previous&.each { |key, value| ENV[key] = value }
  end
end
