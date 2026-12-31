# frozen_string_literal: true

require 'json'
require_relative 'request_error'

module FriendlyPhotos
  class ErrorReporter
    URL = %r{https?://\S+}

    def initialize(logger:, notifier: nil)
      @logger = logger
      @notifier = notifier
    end

    def report(event:, error: nil, **context)
      payload = payload_for(event, error, context)
      @logger.warn(JSON.generate(payload))
      notify(event, error, payload)
    end

    private

    def payload_for(event, error, context)
      {
        event: event.to_s,
        provider: safe_provider(context),
        error_class: error&.class&.name,
        cause_class: cause_class(error),
        error_message: safe_message(error)
      }.compact
    end

    def safe_provider(context)
      value = context[:provider]
      return if value.nil?

      value.to_s[0, 80]
    end

    def cause_class(error)
      cause = error&.cause
      return if cause.nil? || cause.equal?(error)

      cause.class.name
    end

    def safe_message(error)
      return unless error.is_a?(RequestError)

      error.message.to_s.gsub(URL, '[url]')[0, 200]
    end

    def notify(event, error, payload)
      return if @notifier.nil?

      @notifier.capture(event: event, error: error, context: notifier_context(payload))
    rescue StandardError => e
      @logger.warn(JSON.generate(notifier_failure(e)))
    end

    def notifier_context(payload)
      payload.except(:error_message)
    end

    def notifier_failure(error)
      { event: 'friendly_photos_notifier_failed', error_class: error.class.name }
    end
  end
end
