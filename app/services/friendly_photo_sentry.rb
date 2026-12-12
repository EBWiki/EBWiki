# frozen_string_literal: true

class FriendlyPhotoSentry
  def self.from_env(env = ENV)
    dsn = env['SENTRY_DSN'].to_s.strip
    return if dsn.empty?

    new(dsn)
  end

  def initialize(dsn, client: nil)
    @dsn = dsn
    @client = client
  end

  def capture(event:, error:, context:)
    extra = context.merge(error_class: error&.class&.name).compact
    if error
      sink.capture_exception(cleaned(error), extra: extra)
    else
      sink.capture_message(event.to_s, level: :warning, extra: extra)
    end
  end

  private

  def sink
    @client || live_client
  end

  def live_client
    require 'sentry-ruby'
    configure
    Sentry
  end

  def configure
    return if Sentry.initialized?

    dsn = @dsn
    Sentry.init do |config|
      config.dsn = dsn
      config.send_default_pii = false
      config.max_breadcrumbs = 0
    end
  end

  def cleaned(error)
    copy = StandardError.new(error.class.name)
    copy.set_backtrace(error.backtrace)
    copy
  end
end
