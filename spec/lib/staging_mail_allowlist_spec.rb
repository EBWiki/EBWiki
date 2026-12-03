# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('lib/staging_mail_allowlist')

RSpec.describe StagingMailAllowlist do
  def message(to: nil, cc: nil, bcc: nil)
    Mail::Message.new.tap do |mail|
      mail.to = to
      mail.cc = cc
      mail.bcc = bcc
      mail.perform_deliveries = true
    end
  end

  describe '.from_env' do
    it 'reads comma-separated addresses, ignoring case and blanks' do
      env = { 'STAGING_MAIL_ALLOWLIST' => ' Tester@Example.org, ,qa@example.org ' }
      guard = described_class.from_env(env)

      expect(guard.allowed?('tester@example.org')).to be(true)
      expect(guard.allowed?('QA@example.org')).to be(true)
      expect(guard.allowed?('other@example.org')).to be(false)
    end

    it 'allows nobody when the variable is missing' do
      guard = described_class.from_env({})

      expect(guard.allowed?('tester@example.org')).to be(false)
      expect(guard.allowed?('')).to be(false)
    end
  end

  describe '#delivering_email' do
    subject(:guard) { described_class.new('tester@example.org') }

    it 'keeps allowed recipients and drops the rest from to, cc and bcc' do
      mail = message(to: %w[tester@example.org follower@example.com],
                     cc: 'follower@example.com',
                     bcc: %w[TESTER@example.org other@example.com])

      guard.delivering_email(mail)

      expect(mail.to).to eq(['tester@example.org'])
      expect(mail.cc).to be_blank
      expect(mail.bcc).to eq(['TESTER@example.org'])
      expect(mail.perform_deliveries).to be(true)
    end

    it 'cancels a message when no recipient is allowed' do
      mail = message(to: 'follower@example.com', bcc: 'other@example.com')

      guard.delivering_email(mail)

      expect(mail.to).to be_blank
      expect(mail.bcc).to be_blank
      expect(mail.perform_deliveries).to be(false)
    end

    it 'does not match an allowed address hidden inside a longer one' do
      mail = message(to: 'tester@example.org.attacker.com')

      guard.delivering_email(mail)

      expect(mail.perform_deliveries).to be(false)
    end
  end

  describe 'registered as an Action Mailer interceptor' do
    let(:guard) { described_class.new('tester@example.org') }
    let(:state) { FactoryBot.create(:state) }
    let(:this_case) { Case.create!(attributes_for(:case, state_id: state.id)) }
    let(:follower) { FactoryBot.create(:user, email: 'real.follower@example.com') }
    let(:tester) { FactoryBot.create(:user, email: 'tester@example.org') }
    let(:editor) { FactoryBot.create(:user, email: 'editor@example.com') }

    before do
      ActionMailer::Base.perform_deliveries = true
      ActionMailer::Base.deliveries.clear
      ActionMailer::Base.register_interceptor(guard)
      allow(this_case).to receive_message_chain('versions.last.whodunnit').and_return(editor.id)
      allow(this_case).to receive_message_chain('versions.last.comment').and_return('Comment')
    end

    after do
      ActionMailer::Base.unregister_interceptor(guard)
      ActionMailer::Base.deliveries.clear
    end

    it 'sends a real case follower nothing when a case is updated' do
      follower.follow(this_case)

      CaseMailer.send_followers_email(users: this_case.followers, this_case: this_case).deliver_now

      expect(ActionMailer::Base.deliveries).to be_empty
    end

    it 'still delivers to a tester on the allow-list' do
      CaseMailer.send_followers_email(users: [tester], this_case: this_case).deliver_now

      expect(ActionMailer::Base.deliveries.map(&:to)).to eq([['tester@example.org']])
    end
  end
end
