# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FriendlyPhotos::SignedCandidate do
  include ActiveSupport::Testing::TimeHelpers

  let(:verifier) { ActiveSupport::MessageVerifier.new('test-secret') }
  let(:fields) { { image_url: 'https://upload.wikimedia.org/a.jpg', author: 'Jane', likely_mugshot: '0' } }

  def signer(scope: 'Case:1', lifetime: described_class::LIFETIME)
    described_class.new(verifier: verifier, scope: scope, lifetime: lifetime)
  end

  it 'reads back the fields it signed, with symbol keys' do
    expect(signer.read(signer.token(fields))).to eq(fields)
  end

  it 'returns nil for a blank or malformed token' do
    expect(signer.read(nil)).to be_nil
    expect(signer.read('')).to be_nil
    expect(signer.read('not-a-token')).to be_nil
  end

  it 'returns nil for a token signed for another scope' do
    token = signer(scope: 'Case:2').token(fields)

    expect(signer.read(token)).to be_nil
  end

  it 'returns nil for a token signed with another key' do
    other = described_class.new(verifier: ActiveSupport::MessageVerifier.new('other-secret'), scope: 'Case:1')

    expect(signer.read(other.token(fields))).to be_nil
  end

  it 'returns nil once the lifetime has passed' do
    token = signer(lifetime: 60).token(fields)

    travel 61.seconds do
      expect(signer.read(token)).to be_nil
    end
  end
end
