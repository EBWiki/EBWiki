# frozen_string_literal: true

# Sends photo finder failures to the app's existing Rollbar setup. Only the
# event name, provider and error class go out: never the search text, a web
# address or the original error message.
class FriendlyPhotoRollbar
  def capture(event:, error:, context:)
    extra = context.merge(event: event.to_s, error_class: error&.class&.name).compact
    Rollbar.warning(error ? cleaned(error) : event.to_s, extra)
  end

  private

  def cleaned(error)
    copy = StandardError.new(error.class.name)
    copy.set_backtrace(error.backtrace)
    copy
  end
end
