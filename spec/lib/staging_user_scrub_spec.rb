# frozen_string_literal: true

require 'rails_helper'
require 'staging_user_scrub'

RSpec.describe StagingUserScrub do
  let!(:user) do
    create(:user, email: 'family@example.com').tap do |u|
      u.update_columns(reset_password_token: 'reset-token', reset_password_sent_at: Time.current,
                       confirmation_token: 'confirm-token', current_sign_in_ip: '203.0.113.7',
                       last_sign_in_ip: '203.0.113.8', remember_created_at: Time.current)
    end
  end
  let!(:other_user) { create(:user, email: 'analyst@example.org') }

  describe '#call' do
    context 'when Rails is running in staging' do
      let(:env_keys) do
        %w[STAGING_EXPECTED_POSTGRES_DB STAGING_EXPECTED_POSTGRES_HOST
           STAGING_EXPECTED_POSTGRES_PORT PGHOSTADDR PGSERVICE]
      end

      around do |example|
        previous = env_keys.to_h { |key| [key, ENV.fetch(key, nil)] }
        example.run
      ensure
        previous.each { |key, value| ENV[key] = value }
      end

      before do
        allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new('staging'))
        target = described_class.active_database_target(User.connection)
        ENV['STAGING_EXPECTED_POSTGRES_DB'] = target[:db]
        ENV['STAGING_EXPECTED_POSTGRES_HOST'] = target[:host]
        ENV['STAGING_EXPECTED_POSTGRES_PORT'] = nil
        ENV['PGHOSTADDR'] = nil
        ENV['PGSERVICE'] = nil
      end

      [nil, '', '   ', 'a-different-database'].each do |expected|
        it "refuses before scrubbing when the configured database is #{expected.inspect}" do
          ENV['STAGING_EXPECTED_POSTGRES_DB'] = expected
          scrub = described_class.new(environment: 'test')
          expect(scrub).not_to receive(:scrub_all)

          expect { scrub.call }.to raise_error(StagingUserScrub::RefusedError, /staging database/)
          expect(user.reload.email).to eq('family@example.com')
        end
      end

      [nil, '', '   ', 'other-server.example.internal'].each do |expected_host|
        it "refuses before scrubbing when the configured host is #{expected_host.inspect}" do
          ENV['STAGING_EXPECTED_POSTGRES_HOST'] = expected_host
          scrub = described_class.new(environment: 'test')
          expect(scrub).not_to receive(:scrub_all)

          expect { scrub.call }.to raise_error(StagingUserScrub::RefusedError, /staging database/)
          expect(user.reload.email).to eq('family@example.com')
        end
      end

      it 'refuses a same-name database on a different server before any writes' do
        allow(StagingUserScrub::TargetGuard).to receive(:active_target).and_return(
          host: 'prod-db.example.internal',
          db: User.connection.current_database,
          port: '5432'
        )
        ENV['STAGING_EXPECTED_POSTGRES_DB'] = User.connection.current_database
        ENV['STAGING_EXPECTED_POSTGRES_HOST'] = 'staging-db.example.internal'
        scrub = described_class.new
        expect(scrub).not_to receive(:scrub_all)

        expect { scrub.call }.to raise_error(StagingUserScrub::RefusedError, /prod-db\.example\.internal/)
        expect(user.reload.email).to eq('family@example.com')
      end

      it 'refuses before scrubbing when an expected port is set and does not match' do
        actual_port = User.connection.raw_connection.port.to_i
        ENV['STAGING_EXPECTED_POSTGRES_PORT'] = (actual_port + 1).to_s
        scrub = described_class.new
        expect(scrub).not_to receive(:scrub_all)

        expect { scrub.call }.to raise_error(StagingUserScrub::RefusedError,
                                             /STAGING_EXPECTED_POSTGRES_PORT.*:#{actual_port}\//)
        expect(user.reload.email).to eq('family@example.com')
      end

      it 'allows the scrub when the expected port is the connected one' do
        ENV['STAGING_EXPECTED_POSTGRES_PORT'] = User.connection.raw_connection.port.to_s
        described_class.new.call
        expect(user.reload.email).to eq("user-#{user.id}@example.invalid")
      end

      it 'allows the scrub on the configured staging server and database' do
        described_class.new.call
        expect(user.reload.email).to eq("user-#{user.id}@example.invalid")
      end
    end

    it 'rewrites each email to a unique example.invalid address' do
      described_class.new.call

      expect(user.reload.email).to eq("user-#{user.id}@example.invalid")
      expect(other_user.reload.email).to eq("user-#{other_user.id}@example.invalid")
    end

    it 'leaves no password that signs in' do
      described_class.new.call

      expect(user.reload.encrypted_password).to eq('')
      expect(user.valid_password?('password')).to be(false)
    end

    it 'clears tokens and sign-in IPs' do
      described_class.new.call
      user.reload

      expect(user.reset_password_token).to be_nil
      expect(user.reset_password_sent_at).to be_nil
      expect(user.confirmation_token).to be_nil
      expect(user.remember_created_at).to be_nil
      expect(user.current_sign_in_ip).to be_nil
      expect(user.last_sign_in_ip).to be_nil
    end

    it 'keeps every user row' do
      expect { described_class.new.call }.not_to change(User, :count)
    end

    it 'returns a clean report' do
      report = described_class.new.call

      expect(report).to be_clean
      expect(report.users).to eq(2)
    end

    it 'can run twice with the same result' do
      described_class.new.call

      expect(described_class.new.call).to be_clean
      expect(user.reload.email).to eq("user-#{user.id}@example.invalid")
    end

    it "finishes when a later batch holds an earlier user's final address" do
      other_user.update_column(:email, "user-#{user.id}@example.invalid")

      expect(described_class.new(batch_size: 1).call).to be_clean
      expect(user.reload.email).to eq("user-#{user.id}@example.invalid")
      expect(other_user.reload.email).to eq("user-#{other_user.id}@example.invalid")
      expect(described_class.new(batch_size: 1).call).to be_clean
    end

    it 'sends no mail' do
      expect { described_class.new.call }.not_to(change { ActionMailer::Base.deliveries.count })
    end

    %w[production development].each do |environment|
      it "refuses to run in #{environment} and changes nothing" do
        expect { described_class.new(environment: environment).call }
          .to raise_error(StagingUserScrub::RefusedError, /#{environment}/)
        expect(user.reload.email).to eq('family@example.com')
      end
    end
  end

  describe '#report' do
    it 'counts every kind of personal data still present' do
      report = described_class.new.report

      expect(report.users).to eq(2)
      expect(report.real_emails).to eq(2)
      expect(report.usable_passwords).to eq(2)
      expect(report.open_tokens).to eq(1)
      expect(report.sign_in_ips).to eq(1)
      expect(report.stored_times).to eq(1)
      expect(report).not_to be_clean
    end

    it 'counts an example.invalid address that is not the scrubbed one' do
      described_class.new.call
      user.update_column(:email, 'jane.smith@example.invalid')

      report = described_class.new.report

      expect(report.real_emails).to eq(1)
      expect(report).not_to be_clean
    end

    %i[remember_created_at reset_password_sent_at].each do |column|
      it "is not clean while only #{column} is still stored" do
        described_class.new.call
        user.update_column(column, Time.current)

        report = described_class.new.report

        expect(report.stored_times).to eq(1)
        expect(report).not_to be_clean
      end
    end

    it 'changes nothing' do
      expect { described_class.new.report }.not_to(change { user.reload.attributes })
    end

    it 'summarizes the counts in one line' do
      expect(described_class.new.report.summary).to eq(
        'users: 2, real emails: 2, usable password hashes: 2, ' \
        'open reset or confirmation tokens: 1, stored sign-in IPs: 1, ' \
        'remember-me or reset-request times: 1, ' \
        'account names not replaced: 2, profile links not replaced: 2, ' \
        'users with profile fields: 0, ' \
        'visitor IPs, user agents, cities and regions: 0, edit-history IPs: 0, message texts: 0, ' \
        'conversation subjects: 0, earlier profile links: 0, rollout author names: 0'
      )
    end
  end

  describe 'personal data outside the users table' do
    def table(name)
      Class.new(ApplicationRecord) do
        self.table_name = name
        self.inheritance_column = :_type_disabled
      end
    end

    let(:visits) { table('visits') }
    let(:versions) { table('versions') }
    let(:conversations) { table('mailboxer_conversations') }
    let(:notifications) { table('mailboxer_notifications') }

    before do
      visits.create!(id: SecureRandom.uuid, user_id: user.id, ip: '203.0.113.9',
                     user_agent: 'Mozilla/5.0', city: 'Albany', region: 'New York',
                     country: 'United States', started_at: Time.current)
      versions.create!(item_type: 'Case', item_id: 1, event: 'update',
                       whodunnit: user.id.to_s, ip: '198.51.100.4')
      conversation = conversations.create!(subject: 'About my brother')
      notifications.create!(type: 'Mailboxer::Message', subject: 'About my brother',
                            body: 'Private message text', sender_id: user.id,
                            sender_type: 'User', conversation_id: conversation.id)
    end

    it 'clears visitor IPs, user agents, cities and regions but keeps the visit rows' do
      expect { described_class.new.call }.not_to change(visits, :count)

      visit = visits.first
      expect([visit.ip, visit.user_agent, visit.city, visit.region]).to all(be_nil)
      expect(visit.country).to eq('United States')
    end

    it 'clears edit-history IPs but keeps who made each edit' do
      described_class.new.call

      version = versions.find_by!(item_type: 'Case', item_id: 1)
      expect(version.ip).to be_nil
      expect(version.whodunnit).to eq(user.id.to_s)
    end

    it 'replaces private message text and conversation subjects' do
      expect { described_class.new.call }.not_to change(notifications, :count)

      expect(notifications.first.attributes.slice('subject', 'body'))
        .to eq('subject' => 'Message', 'body' => 'Message text removed on staging.')
      expect(conversations.first.subject).to eq('Conversation')
    end

    it 'counts what is left in each table, and nothing after the scrub' do
      expect(described_class.new.report.other_records).to eq(
        'visitor IPs, user agents, cities and regions' => 1, 'edit-history IPs' => 1,
        'message texts' => 1, 'conversation subjects' => 1,
        'earlier profile links' => 0, 'rollout author names' => 0
      )

      report = described_class.new.call
      expect(report.other_records.values).to all(be_zero)
      expect(report).to be_clean
    end

    it 'is not clean while only these tables still hold personal data' do
      described_class.new(other_tables: []).call

      expect(described_class.new.report).not_to be_clean
    end

    it 'counts a row when any single checked field still holds a value' do
      checks = [
        [visits, 'ip', '203.0.113.9', 'visitor IPs, user agents, cities and regions'],
        [visits, 'user_agent', 'Mozilla/5.0', 'visitor IPs, user agents, cities and regions'],
        [visits, 'city', 'Albany', 'visitor IPs, user agents, cities and regions'],
        [visits, 'region', 'New York', 'visitor IPs, user agents, cities and regions'],
        [versions, 'ip', '198.51.100.4', 'edit-history IPs'],
        [notifications, 'subject', 'About my brother', 'message texts'],
        [notifications, 'body', 'Private message text', 'message texts'],
        [conversations, 'subject', 'About my brother', 'conversation subjects']
      ]
      described_class.new.call

      checks.each do |model, column, value, label|
        row = model.first
        original = row[column]
        row.update_columns(column => value)
        report = described_class.new.report

        expect(report.other_records[label]).to eq(1), "#{model.table_name}.#{column} not counted"
        expect(report).not_to be_clean
        row.update_columns(column => original)
      end
    end

    it 'refuses in production even when the caller passes an allowed environment' do
      allow(Rails).to receive(:env).and_return(ActiveSupport::EnvironmentInquirer.new('production'))

      expect { described_class.new(environment: 'test', other_tables: []).call }
        .to raise_error(StagingUserScrub::RefusedError, /production/)
      expect(user.reload.email).to eq('family@example.com')
    end

    it 'leaves these tables alone when it refuses to run' do
      expect { described_class.new(environment: 'production').call }
        .to raise_error(StagingUserScrub::RefusedError)
      expect(visits.first.ip).to eq('203.0.113.9')
      expect(notifications.first.body).to eq('Private message text')
    end

    it 'rolls back every change when a later table scrub fails' do
      failing = instance_double(StagingUserScrub::TableScrub, label: 'failing table')
      allow(failing).to receive(:call).and_raise(ActiveRecord::StatementInvalid, 'boom')
      scrub = described_class.new(other_tables: [*StagingUserScrub::OTHER_TABLES, failing])

      expect { scrub.call }.to raise_error(ActiveRecord::StatementInvalid, /boom/)
      expect(user.reload.email).to eq('family@example.com')
      expect(visits.first.ip).to eq('203.0.113.9')
      expect(notifications.first.body).to eq('Private message text')
    end

    it 'rolls back its own changes when called inside an outer transaction' do
      failing = instance_double(StagingUserScrub::TableScrub, label: 'failing table')
      allow(failing).to receive(:call).and_raise(ActiveRecord::StatementInvalid, 'boom')
      scrub = described_class.new(other_tables: [*StagingUserScrub::OTHER_TABLES, failing])

      ActiveRecord::Base.transaction do
        expect { scrub.call }.to raise_error(ActiveRecord::StatementInvalid, /boom/)
        expect(user.reload.email).to eq('family@example.com')
        expect(visits.first.ip).to eq('203.0.113.9')
        expect(notifications.first.body).to eq('Private message text')
        raise ActiveRecord::Rollback
      end
    end
  end
end
