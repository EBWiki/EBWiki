# frozen_string_literal: true

# Releases the admin-reset Postgres advisory lock without masking errors from the reset body.
module AdminPasswordResetAdvisoryLock
  module_function

  def release(connection)
    connection.select_value(
      "SELECT pg_advisory_unlock(#{AdminPasswordReset::ADVISORY_LOCK_CLASS_ID}, " \
      "#{AdminPasswordReset::ADVISORY_LOCK_OBJECT_ID})"
    )
  rescue StandardError => e
    Rails.logger.warn(
      "admin password reset advisory unlock failed: #{e.class}: #{e.message}"
    )
  end
end
