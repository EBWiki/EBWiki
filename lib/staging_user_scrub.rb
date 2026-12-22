# frozen_string_literal: true

require_relative 'staging_user_scrub/table_scrub'

# Removes personal data from every user row after a copy of real data has been
# restored onto staging. Case data is not touched.
#
# Each email becomes user-<id>@example.invalid, so it stays unique and can never
# receive mail. The password hash is blanked, which Devise treats as a password
# that never matches. Reset and confirmation tokens and sign-in IPs are cleared.
# Visitor and edit-history IPs and private message text in other tables are
# overwritten too (see OTHER_TABLES).
class StagingUserScrub
  EMAIL_DOMAIN = 'example.invalid'
  ALLOWED_ENVIRONMENTS = %w[staging test].freeze
  EXPECTED_STAGING_DB_ENV = 'STAGING_EXPECTED_POSTGRES_DB'
  EXPECTED_STAGING_HOST_ENV = 'STAGING_EXPECTED_POSTGRES_HOST'
  EXPECTED_STAGING_PORT_ENV = 'STAGING_EXPECTED_POSTGRES_PORT'
  SCRUBBED_COLUMNS =
    "email = 'user-' || id || '@#{EMAIL_DOMAIN}', encrypted_password = '', " \
    'reset_password_token = NULL, reset_password_sent_at = NULL, ' \
    'remember_created_at = NULL, confirmation_token = NULL, ' \
    'current_sign_in_ip = NULL, last_sign_in_ip = NULL'.freeze

  MESSAGE_SUBJECT = 'Message'
  MESSAGE_BODY = 'Message text removed on staging.'
  CONVERSATION_SUBJECT = 'Conversation'
  OTHER_TABLES = [
    TableScrub.new(table: 'visits', label: 'visitor IPs, user agents, cities and regions',
                   values: { ip: nil, user_agent: nil, city: nil, region: nil }),
    TableScrub.new(table: 'versions', label: 'edit-history IPs', values: { ip: nil }),
    TableScrub.new(table: 'mailboxer_notifications', label: 'message texts',
                   values: { subject: MESSAGE_SUBJECT, body: MESSAGE_BODY }),
    TableScrub.new(table: 'mailboxer_conversations', label: 'conversation subjects',
                   values: { subject: CONVERSATION_SUBJECT })
  ].freeze

  class RefusedError < StandardError; end

  def self.verify_staging_database!(connection:)
    target = active_database_target(connection)
    return if staging_target_matches?(target)

    raise RefusedError,
          "Refusing to scrub: #{EXPECTED_STAGING_HOST_ENV}/#{EXPECTED_STAGING_DB_ENV} " \
          "is unset or does not match the active staging database " \
          "(#{target[:host].presence || 'unknown'}/#{target[:db].presence || 'unknown'})"
  end

  def self.active_database_target(connection)
    {
      host: active_connection_host(connection),
      db: connection.current_database.to_s.strip,
      port: active_connection_port(connection)
    }
  end

  def self.staging_target_matches?(target)
    expected_db = ENV.fetch(EXPECTED_STAGING_DB_ENV, nil).to_s.strip
    expected_host = ENV.fetch(EXPECTED_STAGING_HOST_ENV, nil).to_s.strip.downcase
    expected_port = ENV.fetch(EXPECTED_STAGING_PORT_ENV, nil).to_s.strip

    expected_db.present? && target[:db] == expected_db &&
      expected_host.present? && target[:host] == expected_host &&
      (expected_port.blank? || target[:port] == expected_port)
  end

  def self.active_connection_host(connection)
    raw = connection.respond_to?(:raw_connection) ? connection.raw_connection : nil
    host = (raw.host if raw.respond_to?(:host)).presence || connection.pool.db_config.host
    host.to_s.strip.downcase
  end

  def self.active_connection_port(connection)
    raw = connection.respond_to?(:raw_connection) ? connection.raw_connection : nil
    port = (raw.port if raw.respond_to?(:port)).presence ||
           connection.pool.db_config.configuration_hash[:port]
    port.to_s.strip
  end

  Report = Struct.new(:users, :real_emails, :usable_passwords, :open_tokens, :sign_in_ips,
                      :other_records, keyword_init: true) do
    def clean?
      [real_emails, usable_passwords, open_tokens, sign_in_ips, *other_records.values].all?(&:zero?)
    end

    def summary
      ["users: #{users}, real emails: #{real_emails}",
       "usable password hashes: #{usable_passwords}",
       "open reset or confirmation tokens: #{open_tokens}",
       "stored sign-in IPs: #{sign_in_ips}",
       *other_records.map { |label, count| "#{label}: #{count}" }].join(', ')
    end
  end

  def initialize(environment: Rails.env, users: User.all, batch_size: 1000,
                 other_tables: OTHER_TABLES)
    @environment = environment.to_s
    @users = users
    @batch_size = batch_size
    @other_tables = other_tables
  end

  # Emails go through a temporary address unique to this run first. Otherwise a
  # row still holding another user's final address would trip the unique email
  # index and stop the scrub.
  def call
    refuse_outside_allowed_environments

    # requires_new gives the scrub its own savepoint when a caller (or a spec)
    # already holds a transaction, so a failure rolls back every step of it.
    @users.klass.transaction(requires_new: true) do
      verify_staging_database if Rails.env.staging? || @environment == 'staging'
      scrub_all
    end
    report
  end

  def report
    Report.new(users: @users.count, real_emails: real_emails, usable_passwords: usable_passwords,
               open_tokens: open_tokens, sign_in_ips: sign_in_ips,
               other_records: @other_tables.to_h { |table| [table.label, table.leftover] })
  end

  private

  def scrub_all
    temporary_email = "'scrub-#{SecureRandom.hex(8)}-' || id || '@#{EMAIL_DOMAIN}'"
    update_users("email = #{temporary_email}")
    update_users(SCRUBBED_COLUMNS)
    @other_tables.each(&:call)
  end

  # Both the requested environment and the real Rails environment must be
  # allowed, so passing environment: 'test' can't unlock a production run.
  def refuse_outside_allowed_environments
    refused = [@environment, Rails.env.to_s].uniq - ALLOWED_ENVIRONMENTS
    return if refused.empty?

    raise RefusedError, "Refusing to scrub users in #{refused.join(' and ')}; " \
                        "allowed: #{ALLOWED_ENVIRONMENTS.join(', ')}"
  end

  def verify_staging_database
    self.class.verify_staging_database!(connection: @users.klass.connection)
  end

  def update_users(assignments)
    @users.in_batches(of: @batch_size) do |batch|
      # rubocop:disable-next Rails/SkipsModelValidations -- callbacks would send mail or redo slugs
      batch.update_all(assignments)
    end
  end

  def real_emails
    @users.where.not('email LIKE ?', "%@#{EMAIL_DOMAIN}").count
  end

  def usable_passwords
    @users.where.not(encrypted_password: '').count
  end

  def open_tokens
    any_present(:reset_password_token, :confirmation_token)
  end

  def sign_in_ips
    any_present(:current_sign_in_ip, :last_sign_in_ip)
  end

  def any_present(first, second)
    @users.where.not(first => nil).or(@users.where.not(second => nil)).count
  end
end
