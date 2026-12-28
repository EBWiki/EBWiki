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
  let!(:version) do
    PaperTrail::Version.create!(item_type: 'Case', item_id: 1, event: 'update', ip: '203.0.113.9')
  end
  before do
    described_class::Session.create!(session_id: 'restored-session', data: 'data')
    described_class::Visit.create!(id: SecureRandom.uuid, ip: '203.0.113.10')
    described_class::Event.create!(id: SecureRandom.uuid, name: 'view')
  end

  describe '#call' do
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

    it 'clears editor IPs and keeps the change history' do
      expect { described_class.new.call }.not_to change(PaperTrail::Version, :count)
      expect(version.reload.ip).to be_nil
    end

    it 'deletes the session, visit and event rows' do
      described_class.new.call

      expect(described_class::LOG_MODELS.sum(&:count)).to eq(0)
    end

    it 'changes nothing when personal data would be left' do
      scrub = described_class.new
      allow(scrub).to receive(:clear_request_details)

      expect { scrub.call }.to raise_error(described_class::LeftoverDataError)
      expect(user.reload.email).to eq('family@example.com')
    end

    it 'keeps public profile fields and the user count' do
      name = user.name

      expect { described_class.new.call }.not_to change(User, :count)
      expect(user.reload.name).to eq(name)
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
      expect(report.editor_ips).to eq(1)
      expect(report.log_rows).to eq(3)
      expect(report).not_to be_clean
    end

    it 'counts an example.invalid address that is not the scrubbed one' do
      user.update_column(:email, 'jane.smith@example.invalid')

      expect(described_class.new.report.real_emails).to eq(2)
    end

    it 'counts a remember-me time on its own' do
      other_user.update_column(:remember_created_at, Time.current)

      expect(described_class.new.report.open_tokens).to eq(2)
    end

    it 'changes nothing' do
      expect { described_class.new.report }.not_to(change { user.reload.attributes })
    end

    it 'summarizes the counts in one line' do
      expect(described_class.new.report.summary).to eq(
        'users: 2, real emails: 2, usable password hashes: 2, ' \
        'leftover tokens or remember-me times: 1, stored sign-in IPs: 1, ' \
        'stored editor IPs: 1, session and visit log rows: 3'
      )
    end
  end
end
