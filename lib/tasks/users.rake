# frozen_string_literal: true

require 'admin_password_reset'

namespace :users do
  desc 'Reset an admin password and store login in Doppler (pass email only)'
  task :reset_admin_password, [:email] => :environment do |_task, args|
    email = args[:email].to_s.strip
    if email.blank?
      warn 'Usage: bin/rails "users:reset_admin_password[admin@example.org]"'
      exit 1
    end

    puts AdminPasswordReset.new(email: email).call
  rescue AdminPasswordReset::Error, DopplerAccountsSecrets::Error => e
    warn e.message
    exit 1
  end

  desc 'mark all users as confirmed'
  task confirm_all: :environment do
    p 'Start confirming users'
    User.where(confirmed_at: nil).in_batches do |group|
      # rubocop:disable-next Rails/SkipsModelValidations -- intentional bulk update, validations not needed
      group.update_all(confirmed_at: Time.current)
    end
    p 'All users are confirmed'
  end
end
