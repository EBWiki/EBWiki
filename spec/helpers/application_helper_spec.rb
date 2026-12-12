# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ApplicationHelper, type: :helper do
  describe '#avatar_url' do
    let(:user) { instance_double(User, email: '  Someone@Example.COM ') }
    let(:expected_hash) { Digest::SHA256.hexdigest('someone@example.com') }

    it 'hashes the trimmed, lowercased email with SHA-256' do
      expect(helper.avatar_url(user, 200)).to include("/avatar/#{expected_hash}")
    end

    it 'uses https and passes the size' do
      expect(helper.avatar_url(user, 200))
        .to eq("https://gravatar.com/avatar/#{expected_hash}?s=200")
    end

    it 'does not use an MD5 hash' do
      md5 = Digest::MD5.hexdigest('someone@example.com')
      expect(helper.avatar_url(user, 80)).not_to include(md5)
    end
  end
end
