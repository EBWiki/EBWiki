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
      .to raise_error(SystemExit)
      .and output(/Refusing to scrub users in production/).to_stderr
    expect(user.reload.email).to eq('family@example.com')
  end
end

describe 'staging:scrub_users_check' do
  include_context 'rake'

  let!(:user) { create(:user, email: 'family@example.com') }

  it 'exits non-zero when personal data remains and changes nothing' do
    expect { subject.invoke }
      .to raise_error(SystemExit)
      .and output(/real emails: 1/).to_stdout
      .and output(/Personal data found/).to_stderr
    expect(user.reload.email).to eq('family@example.com')
  end

  it 'passes after a scrub' do
    StagingUserScrub.new.call

    expect { subject.invoke }.to output(/real emails: 0/).to_stdout
  end
end

describe 'lib/tasks/staging.rake' do
  it 'loads before the Rails environment does' do
    script = "require 'rake'; extend Rake::DSL; load 'lib/tasks/staging.rake'"

    expect(system(RbConfig.ruby, '-Ilib', '-e', script)).to be(true)
  end
end
