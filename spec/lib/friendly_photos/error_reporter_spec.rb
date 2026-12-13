# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FriendlyPhotos::ErrorReporter do
  let(:logger) { MemoryLogger.new }
  let(:notifier) { SpyNotifier.new }

  def report(**kwargs)
    described_class.new(logger: logger, notifier: notifier).report(**kwargs)
  end

  it 'writes a structured log line without the search text or a web address' do
    error = StandardError.new('lookup failed for Jane Doe at https://example.test/secret')

    described_class.new(logger: logger).report(
      event: 'commons_rights_lookup_failed',
      error: error,
      provider: 'wikimedia_commons',
      query: 'Jane Doe',
      filename: 'Jane_Doe_portrait.jpg'
    )

    line = logger.lines.join
    payload = JSON.parse(logger.lines.first)
    expect(payload['event']).to eq('commons_rights_lookup_failed')
    expect(payload['provider']).to eq('wikimedia_commons')
    expect(payload['error_class']).to eq('StandardError')
    expect(payload).not_to have_key('error_message')
    expect(line).not_to include('Jane')
    expect(line).not_to include('https://')
  end

  it 'records a safe code for our own request errors' do
    described_class.new(logger: logger).report(
      event: 'friendly_photos_source_search_failed',
      error: FriendlyPhotos::RequestError.new('http_500'),
      provider: 'wikipedia'
    )

    payload = JSON.parse(logger.lines.first)
    expect(payload['error_message']).to eq('http_500')
    expect(payload['error_class']).to eq('FriendlyPhotos::RequestError')
  end

  it 'sends the event to the hook when one is configured' do
    report(event: 'commons_rights_empty_response', provider: 'wikimedia_commons')

    expect(notifier.events.first[:event]).to eq('commons_rights_empty_response')
    expect(notifier.events.first[:context][:provider]).to eq('wikimedia_commons')
  end

  it 'logs a hook failure and keeps the original event' do
    failing = Class.new do
      def capture(event:, error:, context:)
        raise 'hook down'
      end
    end.new

    expect do
      described_class.new(logger: logger, notifier: failing).report(
        event: 'commons_rights_empty_response',
        provider: 'wikimedia_commons'
      )
    end.not_to raise_error

    payloads = logger.lines.map { |line| JSON.parse(line) }
    expect(payloads.map { |payload| payload['event'] }).to eq(
      ['commons_rights_empty_response', 'friendly_photos_notifier_failed']
    )
  end
end

class MemoryLogger
  attr_reader :lines

  def initialize
    @lines = []
  end

  def warn(message)
    @lines << message
  end
end

class SpyNotifier
  attr_reader :events

  def initialize
    @events = []
  end

  def capture(event:, error:, context:)
    @events << { event: event, error: error, context: context }
  end
end
