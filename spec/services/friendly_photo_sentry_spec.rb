# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FriendlyPhotoSentry do
  it 'does nothing when no key is configured' do
    expect(described_class.from_env({ 'SENTRY_DSN' => '  ' })).to be_nil
    expect(described_class.from_env({})).to be_nil
  end

  it 'reports the error class without the original message' do
    sink = RecordingSentry.new
    hook = described_class.new('https://example.invalid/1', client: sink)
    error = StandardError.new('Jane Doe https://example.test/secret-token')

    hook.capture(
      event: 'commons_rights_lookup_failed',
      error: error,
      context: { provider: 'wikimedia_commons' }
    )

    recorded = sink.exceptions.first
    expect(recorded[:error].message).to eq('StandardError')
    expect(recorded[:error].message).not_to include('Jane')
    expect(recorded[:error].message).not_to include('secret')
    expect(recorded[:extra][:provider]).to eq('wikimedia_commons')
    expect(sink.messages).to be_empty
  end

  it 'reports an event when there is no exception' do
    sink = RecordingSentry.new
    hook = described_class.new('https://example.invalid/1', client: sink)

    hook.capture(
      event: 'commons_rights_empty_response',
      error: nil,
      context: { provider: 'wikimedia_commons' }
    )

    expect(sink.messages.first[:event]).to eq('commons_rights_empty_response')
    expect(sink.exceptions).to be_empty
  end
end

class RecordingSentry
  attr_reader :exceptions, :messages

  def initialize
    @exceptions = []
    @messages = []
  end

  def capture_exception(error, extra:)
    @exceptions << { error: error, extra: extra }
  end

  def capture_message(event, level:, extra:)
    @messages << { event: event, level: level, extra: extra }
  end
end
