# frozen_string_literal: true

# Staging-only guard for outgoing mail. Staging runs on a copy of live data, so a
# real case follower's address can be in the database. Registered as an Action
# Mailer interceptor, this keeps only recipients on STAGING_MAIL_ALLOWLIST
# (comma-separated addresses) and cancels any message left with no recipient.
# An empty or missing list allows nobody.
class StagingMailAllowlist
  RECIPIENT_FIELDS = %i[to cc bcc].freeze

  def self.from_env(env = ENV)
    new(env.fetch('STAGING_MAIL_ALLOWLIST', ''))
  end

  def initialize(addresses)
    @allowed = Array(addresses).flat_map { |entry| entry.to_s.split(',') }
                               .filter_map { |address| normalize(address) }
                               .to_set
  end

  def allowed?(address)
    normalized = normalize(address)
    !normalized.nil? && @allowed.include?(normalized)
  end

  def delivering_email(message)
    RECIPIENT_FIELDS.each { |field| keep_allowed(message, field) }
    message.perform_deliveries = false if no_recipients?(message)
  end

  private

  def keep_allowed(message, field)
    recipients = Array(message.public_send(field))
    return if recipients.empty?

    message.public_send(:"#{field}=", recipients.select { |address| allowed?(address) }.presence)
  end

  def no_recipients?(message)
    RECIPIENT_FIELDS.all? { |field| Array(message.public_send(field)).empty? }
  end

  def normalize(address)
    stripped = address.to_s.strip.downcase
    stripped.empty? ? nil : stripped
  end
end
