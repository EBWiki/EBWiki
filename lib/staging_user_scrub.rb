# frozen_string_literal: true

require_relative 'staging_user_scrub/report'
require_relative 'staging_user_scrub/table_scrub'
require_relative 'staging_user_scrub/target_guard'
require_relative 'staging_user_scrub/profile'

# Removes personal data from every user row after a copy of real data has been
# restored onto staging. Case data is not touched.
#
# Each email becomes user-<id>@example.invalid, so it stays unique and can never
# receive mail. The password hash is blanked, which Devise treats as a password
# that never matches. Reset and confirmation tokens and sign-in IPs are cleared.
# Account names, profile links and profile fields are replaced (see Profile).
# Visitor and edit-history IPs and private message text in other tables are
# overwritten too (see OTHER_TABLES).
class StagingUserScrub
  EMAIL_DOMAIN = 'example.invalid'
  ALLOWED_ENVIRONMENTS = %w[staging test].freeze
  EXPECTED_STAGING_DB_ENV = 'STAGING_EXPECTED_POSTGRES_DB'
  EXPECTED_STAGING_HOST_ENV = 'STAGING_EXPECTED_POSTGRES_HOST'
  EXPECTED_STAGING_PORT_ENV = 'STAGING_EXPECTED_POSTGRES_PORT'
  SCRUBBED_EMAIL = "'user-' || id || '@#{EMAIL_DOMAIN}'".freeze
  SCRUBBED_COLUMNS =
    "email = #{SCRUBBED_EMAIL}, encrypted_password = '', " \
    'reset_password_token = NULL, reset_password_sent_at = NULL, ' \
    'remember_created_at = NULL, confirmation_token = NULL, ' \
    'current_sign_in_ip = NULL, last_sign_in_ip = NULL, ' \
    "#{Profile::ASSIGNMENTS}".freeze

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
                   values: { subject: CONVERSATION_SUBJECT }),
    *Profile::TABLES
  ].freeze

  class RefusedError < StandardError; end

  def self.verify_staging_database!(connection:)
    TargetGuard.verify!(connection: connection)
  end

  def self.active_database_target(connection)
    TargetGuard.active_target(connection)
  end

  def initialize(environment: Rails.env, users: User.all, batch_size: 1000,
                 other_tables: OTHER_TABLES)
    @environment = environment.to_s
    @users = users
    @batch_size = batch_size
    @other_tables = other_tables
  end

  # Emails and profile links go through temporary values unique to this run
  # first. Otherwise a row still holding another user's final value would trip a
  # unique index and stop the scrub.
  def call
    refuse_outside_allowed_environments

    # requires_new gives the scrub its own savepoint when a caller (or a spec)
    # already holds a transaction, so a failure rolls back every step of it.
    @users.klass.transaction(requires_new: true) do
      verify_target_on_staging
      scrub_all
    end
    report
  end

  # The read-only check has the same guards as the scrub, so a clean result can
  # never come from some other database than the one that was meant.
  def check
    refuse_outside_allowed_environments
    verify_target_on_staging
    report
  end

  def report
    Report.new(users: @users.count, real_emails: real_emails, usable_passwords: usable_passwords,
               open_tokens: open_tokens, sign_in_ips: sign_in_ips,
               stored_times: any_present(:remember_created_at, :reset_password_sent_at),
               account_names: Profile.names_left(@users),
               profile_links: Profile.slugs_left(@users),
               filled_profiles: Profile.filled_in(@users),
               other_records: @other_tables.to_h { |table| [table.label, table.leftover] })
  end

  private

  def scrub_all
    temporary = "'scrub-#{SecureRandom.hex(8)}-' || id"
    update_users("email = #{temporary} || '@#{EMAIL_DOMAIN}', slug = #{temporary}")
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

  def verify_target_on_staging
    return unless Rails.env.staging? || @environment == 'staging'

    self.class.verify_staging_database!(connection: @users.klass.connection)
  end

  def update_users(assignments)
    @users.in_batches(of: @batch_size) do |batch|
      # rubocop:disable-next Rails/SkipsModelValidations -- callbacks would send mail or redo slugs
      batch.update_all(assignments)
    end
  end

  def real_emails
    @users.where("email IS DISTINCT FROM #{SCRUBBED_EMAIL}").count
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
