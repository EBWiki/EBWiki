# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FriendlyPhotoRollbar do
  before { allow(Rollbar).to receive(:warning) }

  it 'reports the error class without the original message' do
    error = StandardError.new('Jane Doe https://example.test/secret-token')
    error.set_backtrace(['lib/friendly_photos/commons_rights.rb:10'])

    described_class.new.capture(
      event: 'commons_rights_lookup_failed',
      error: error,
      context: { provider: 'wikimedia_commons' }
    )

    expect(Rollbar).to have_received(:warning) do |sent, extra|
      expect(sent).to be_a(StandardError)
      expect(sent.message).to eq('StandardError')
      expect(sent.backtrace).to eq(['lib/friendly_photos/commons_rights.rb:10'])
      expect(extra).to eq(
        provider: 'wikimedia_commons',
        event: 'commons_rights_lookup_failed',
        error_class: 'StandardError'
      )
    end
  end

  it 'reports an event name when there is no exception' do
    described_class.new.capture(
      event: 'commons_rights_empty_response',
      error: nil,
      context: { provider: 'wikimedia_commons' }
    )

    expect(Rollbar).to have_received(:warning).with(
      'commons_rights_empty_response',
      { provider: 'wikimedia_commons', event: 'commons_rights_empty_response' }
    )
  end
end
