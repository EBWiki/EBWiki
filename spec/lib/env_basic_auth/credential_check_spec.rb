# frozen_string_literal: true

require_relative '../../../lib/env_basic_auth'

RSpec.describe EnvBasicAuth::CredentialCheck do
  subject(:check) { described_class.new(username: 'reviewer', password: 'secret') }

  it 'matches the expected credentials' do
    expect(check.match?('reviewer', 'secret')).to be(true)
  end

  it 'rejects a wrong password' do
    expect(check.match?('reviewer', 'secreT')).to be(false)
  end

  it 'rejects a wrong username' do
    expect(check.match?('someone', 'secret')).to be(false)
  end

  it 'rejects nil and values of a different length' do
    expect(check.match?(nil, nil)).to be(false)
    expect(check.match?('reviewer', 'secret-and-more')).to be(false)
  end
end
