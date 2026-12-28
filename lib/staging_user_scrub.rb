# frozen_string_literal: true

# Removes personal data after a copy of real data has been restored onto
# staging: user emails, password hashes, tokens and IPs, editor IPs in the change
# history, and the session and visit logs. Case data is not touched.
#
# Each email becomes user-<id>@example.invalid, so it stays unique and can never
# receive mail. The password hash is blanked, which Devise treats as a password
# that never matches.
class StagingUserScrub
  EMAIL_DOMAIN = 'example.invalid'
  ALLOWED_ENVIRONMENTS = %w[staging test].freeze
  SCRUBBED_COLUMNS =
    "email = 'user-' || id || '@#{EMAIL_DOMAIN}', encrypted_password = '', " \
    'reset_password_token = NULL, reset_password_sent_at = NULL, ' \
    'remember_created_at = NULL, confirmation_token = NULL, ' \
    'current_sign_in_ip = NULL, last_sign_in_ip = NULL'.freeze

  class RefusedError < StandardError; end
  class LeftoverDataError < StandardError; end

  # Log tables with no model of their own. Their rows are deleted.
  class Session < ApplicationRecord
    self.table_name = 'sessions'
  end

  class Visit < ApplicationRecord
    self.table_name = 'visits'
  end

  class Event < ApplicationRecord
    self.table_name = 'ahoy_events'
  end

  LOG_MODELS = [Session, Visit, Event].freeze

  Report = Struct.new(:users, :real_emails, :usable_passwords, :open_tokens, :sign_in_ips,
                      :editor_ips, :log_rows, keyword_init: true) do
    def clean?
      to_h.except(:users).values.all?(&:zero?)
    end

    def summary
      "users: #{users}, real emails: #{real_emails}, " \
        "usable password hashes: #{usable_passwords}, " \
        "leftover tokens or remember-me times: #{open_tokens}, " \
        "stored sign-in IPs: #{sign_in_ips}, stored editor IPs: #{editor_ips}, " \
        "session and visit log rows: #{log_rows}"
    end
  end

  def initialize(environment: Rails.env, users: User.all, batch_size: 1000)
    @environment = environment.to_s
    @users = users
    @batch_size = batch_size
  end

  # Emails go through a temporary address unique to this run first. Otherwise a
  # row still holding another user's final address would trip the unique email
  # index and stop the scrub. Anything left over rolls the whole scrub back.
  def call
    refuse_outside_allowed_environments

    temporary_email = "'scrub-#{SecureRandom.hex(8)}-' || id || '@#{EMAIL_DOMAIN}'"
    @users.klass.transaction(requires_new: true) do
      update_users("email = #{temporary_email}")
      update_users(SCRUBBED_COLUMNS)
      clear_request_details
      report.tap { |result| refuse_leftovers(result) }
    end
  end

  def report
    Report.new(users: @users.count, real_emails: real_emails, usable_passwords: usable_passwords,
               open_tokens: open_tokens, sign_in_ips: sign_in_ips,
               editor_ips: editor_ips.count, log_rows: LOG_MODELS.sum(&:count))
  end

  private

  def refuse_outside_allowed_environments
    return if ALLOWED_ENVIRONMENTS.include?(@environment)

    raise RefusedError, "Refusing to scrub users in #{@environment}; " \
                        "allowed: #{ALLOWED_ENVIRONMENTS.join(', ')}"
  end

  def refuse_leftovers(result)
    return if result.clean?

    raise LeftoverDataError, "Personal data would be left, nothing was changed: #{result.summary}"
  end

  def update_users(assignments)
    @users.in_batches(of: @batch_size) do |batch|
      # rubocop:disable-next Rails/SkipsModelValidations -- callbacks would send mail or redo slugs
      batch.update_all(assignments)
    end
  end

  def clear_request_details
    # rubocop:disable-next Rails/SkipsModelValidations -- history rows must not get new versions
    editor_ips.update_all(ip: nil)
    LOG_MODELS.each(&:delete_all)
  end

  def editor_ips
    PaperTrail::Version.where.not(ip: nil)
  end

  def real_emails
    @users.where.not("email = 'user-' || id || ?", "@#{EMAIL_DOMAIN}").count
  end

  def usable_passwords
    @users.where.not(encrypted_password: '').count
  end

  def open_tokens
    any_present(:reset_password_token, :reset_password_sent_at, :confirmation_token,
                :remember_created_at)
  end

  def sign_in_ips
    any_present(:current_sign_in_ip, :last_sign_in_ip)
  end

  def any_present(*columns)
    columns.map { |column| @users.where.not(column => nil) }.reduce(:or).count
  end
end
