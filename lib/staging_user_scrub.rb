# frozen_string_literal: true

# Removes personal data from every user row after a copy of real data has been
# restored onto staging, plus the IP addresses kept in the change history
# and the visit log. Case data is not touched.
#
# Each email becomes user-<id>@example.invalid, so it stays unique and can never
# receive mail. The password hash is blanked, which Devise treats as a password
# that never matches. Reset and confirmation tokens and sign-in IPs are cleared.
class StagingUserScrub
  EMAIL_DOMAIN = 'example.invalid'
  ALLOWED_ENVIRONMENTS = %w[staging test].freeze
  SCRUBBED_COLUMNS =
    "email = 'user-' || id || '@#{EMAIL_DOMAIN}', encrypted_password = '', " \
    'reset_password_token = NULL, reset_password_sent_at = NULL, ' \
    'remember_created_at = NULL, confirmation_token = NULL, ' \
    'current_sign_in_ip = NULL, last_sign_in_ip = NULL'.freeze

  VISIT_COLUMNS = %i[ip user_agent referrer landing_page].freeze

  class RefusedError < StandardError; end

  # The visits table has no model of its own.
  class Visit < ApplicationRecord
    self.table_name = 'visits'
  end

  Report = Struct.new(:users, :real_emails, :usable_passwords, :open_tokens, :sign_in_ips,
                      :editor_ips, :visit_details, keyword_init: true) do
    def clean?
      [real_emails, usable_passwords, open_tokens, sign_in_ips,
       editor_ips, visit_details].all?(&:zero?)
    end

    def summary
      "users: #{users}, real emails: #{real_emails}, " \
        "usable password hashes: #{usable_passwords}, " \
        "open reset or confirmation tokens: #{open_tokens}, stored sign-in IPs: #{sign_in_ips}, " \
        "stored editor IPs: #{editor_ips}, visits with IPs or browser details: #{visit_details}"
    end
  end

  def initialize(environment: Rails.env, users: User.all, batch_size: 1000)
    @environment = environment.to_s
    @users = users
    @batch_size = batch_size
  end

  # Emails go through a temporary address unique to this run first. Otherwise a
  # row still holding another user's final address would trip the unique email
  # index and stop the scrub.
  def call
    refuse_outside_allowed_environments

    temporary_email = "'scrub-#{SecureRandom.hex(8)}-' || id || '@#{EMAIL_DOMAIN}'"
    @users.klass.transaction do
      update_users("email = #{temporary_email}")
      update_users(SCRUBBED_COLUMNS)
      clear_request_details
    end
    report
  end

  def report
    Report.new(users: @users.count, real_emails: real_emails, usable_passwords: usable_passwords,
               open_tokens: open_tokens, sign_in_ips: sign_in_ips,
               editor_ips: editor_ips.count, visit_details: visit_details.count)
  end

  private

  def refuse_outside_allowed_environments
    return if ALLOWED_ENVIRONMENTS.include?(@environment)

    raise RefusedError, "Refusing to scrub users in #{@environment}; " \
                        "allowed: #{ALLOWED_ENVIRONMENTS.join(', ')}"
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
    # rubocop:disable-next Rails/SkipsModelValidations -- plain column clear on a log table
    visit_details.update_all(VISIT_COLUMNS.index_with(nil))
  end

  def editor_ips
    PaperTrail::Version.where.not(ip: nil)
  end

  def visit_details
    VISIT_COLUMNS.map { |column| Visit.where.not(column => nil) }.reduce(:or)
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
