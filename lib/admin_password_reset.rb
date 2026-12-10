# frozen_string_literal: true

require 'doppler_accounts_secrets'
require 'securerandom'

# Resets an admin user's password and stores the login in Doppler (never printed).
class AdminPasswordReset
  class Error < StandardError; end
  class MissingEmailError < Error; end
  class UserNotFoundError < Error; end
  class NotAdminError < Error; end
  class EnvironmentNotAllowedError < Error; end
  class PostDopplerPersistenceError < Error; end

  OPT_IN_ENV = 'ALLOW_ADMIN_PASSWORD_RESET'
  ENVIRONMENT_DENIED_MESSAGE =
    "Refusing to reset admin password: run on staging only. #{OPT_IN_ENV}=1 is allowed " \
    'in development and test, never in production.'.freeze

  GENERATED_PASSWORD_LENGTH = 32

  def self.allowed_environment?
    return false if Rails.env.production?
    return true if Rails.env.staging?

    ENV.fetch(OPT_IN_ENV, nil) == '1'
  end

  def self.ensure_allowed_environment!
    return if allowed_environment?

    raise EnvironmentNotAllowedError, ENVIRONMENT_DENIED_MESSAGE
  end

  def initialize(email:, secrets_client: nil)
    @email = email.to_s.strip.downcase
    @secrets_client = secrets_client || DopplerAccountsSecrets.new
  end

  def call
    self.class.ensure_allowed_environment!
    raise MissingEmailError, 'Email is required.' if @email.blank?

    user = find_admin_user!
    reset_password_for_user!(user)
    success_message(user.email)
  end

  private

  def find_admin_user!
    user = User.find_by(email: @email)
    raise UserNotFoundError, "No user found with email #{@email.inspect}." if user.nil?
    raise NotAdminError, "User #{@email.inspect} is not an admin." unless user.admin?

    user
  end

  def generate_password
    SecureRandom.alphanumeric(GENERATED_PASSWORD_LENGTH)
  end

  def reset_password_for_user!(user)
    generated_secret = prepare_password_change!(user)
    @secrets_client.write_admin_login(email: user.email, password: generated_secret)
    commit_password_change!(user, generated_secret)
  end

  def prepare_password_change!(user)
    generated_secret = nil
    user.with_lock do
      generated_secret = generate_password
      stage_password_change!(user, generated_secret)
      raise_validation_error!(user)
    end
    user.reload
    generated_secret
  end

  def commit_password_change!(user, generated_secret)
    user.with_lock do
      stage_password_change!(user, generated_secret)
      persist_or_raise_after_doppler!(user)
    end
  end

  def persist_or_raise_after_doppler!(user)
    persist_password_change!(user)
  rescue StandardError
    raise_post_doppler_error!(user.email)
  end

  def stage_password_change!(user, generated_secret)
    user.encrypted_password = Devise::Encryptor.digest(User, generated_secret)
    user.confirmed_at = Time.current if user.confirmed_at.nil?
  end

  def raise_validation_error!(user)
    return if user.valid?

    summary = user.errors.full_messages.join(', ')
    raise Error, "Cannot reset password for #{user.email.inspect}: #{summary}"
  end

  def persist_password_change!(user)
    user.save!
    user.unlock_access! if user.respond_to?(:unlock_access!)
  end

  def raise_post_doppler_error!(email)
    raise PostDopplerPersistenceError,
          'Doppler was updated but the database password could not be saved ' \
          "for #{email.inspect}. Run users:reset_admin_password again to issue a new login."
  end

  def success_message(email)
    client = @secrets_client
    "Saved admin login for #{email} to Doppler #{client.project} / #{client.config} " \
      "as #{DopplerAccountsSecrets::EMAIL_SECRET} and #{DopplerAccountsSecrets::PASSWORD_SECRET}."
  end
end
