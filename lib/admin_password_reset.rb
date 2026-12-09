# frozen_string_literal: true

require 'doppler_accounts_secrets'
require 'securerandom'

# Resets an admin user's password and stores the login in Doppler (never printed).
class AdminPasswordReset
  class Error < StandardError; end
  class MissingEmailError < Error; end
  class UserNotFoundError < Error; end
  class NotAdminError < Error; end

  GENERATED_PASSWORD_LENGTH = 32

  def initialize(email:, secrets_client: nil)
    @email = email.to_s.strip.downcase
    @secrets_client = secrets_client || DopplerAccountsSecrets.new
  end

  def call
    raise MissingEmailError, 'Email is required.' if @email.blank?

    user = find_admin_user!
    generated_secret = generate_password

    # Write Doppler before changing the user so a failed upload never leaves a
    # password in the database that operators cannot retrieve.
    @secrets_client.write_admin_login(email: user.email, password: generated_secret)
    apply_password!(user, generated_secret)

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

  def apply_password!(user, generated_secret)
    # codeql[rb/clear-text-storage-sensitive-data]: Devise encrypts on save.
    user.password = generated_secret
    # codeql[rb/clear-text-storage-sensitive-data]: Devise requires confirmation to match password.
    user.password_confirmation = generated_secret
    user.confirmed_at = Time.current if user.confirmed_at.nil?
    user.save!
  rescue ActiveRecord::RecordInvalid
    raise Error, "Could not update password for #{user.email.inspect}."
  end

  def success_message(email)
    client = @secrets_client
    "Saved admin login for #{email} to Doppler #{client.project} / #{client.config} " \
      "as #{DopplerAccountsSecrets::EMAIL_SECRET} and #{DopplerAccountsSecrets::PASSWORD_SECRET}."
  end
end
