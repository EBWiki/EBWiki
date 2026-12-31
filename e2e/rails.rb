# frozen_string_literal: true

require_relative '../lib/ebwiki_e2e'

rails_env = EbwikiE2e.rails_env_name(argv: ARGV)
if EbwikiE2e::FORBIDDEN_RAILS_ENVS.include?(rails_env)
  abort "e2e/rails.rb refuses to run in #{rails_env}."
end
unless EbwikiE2e::PLAYWRIGHT_RAILS_ENVS.include?(rails_env)
  abort "e2e/rails.rb only runs in development or test (current: #{rails_env})."
end

ENV['RAILS_ENV'] = rails_env
ENV['RACK_ENV'] = rails_env
ENV['EBWIKI_E2E'] = '1'

# Boot Rails for Playwright with address lookups disabled, including during seeding.
# Only the forms listed here run. Resetting and seeding replace the data, so they
# also need the caller to say that the database can be lost.
database_task = [['db:reset'], ['db:seed']].include?(ARGV) && ENV['E2E_THROWAWAY_DB'] == '1'
unless ARGV.first == 'server' || database_task
  abort 'e2e/rails.rb runs "server", or "db:reset" and "db:seed" with E2E_THROWAWAY_DB=1.'
end

# In development, Rails also resets the test database unless told not to.
ENV['SKIP_TEST_DATABASE'] = '1' if database_task

require_relative '../config/boot'
require 'rails'
require 'geocoder'

require 'geocoder/stores/active_record'

module GeocoderSkip
  def geocode
    nil
  end

  def fetch_coordinates
    nil
  end
end

Geocoder::Store::ActiveRecord.prepend(GeocoderSkip)

# Keep email in memory so a test run can never send a real message.
ActiveSupport.on_load(:after_initialize) do
  ActionMailer::Base.delivery_method = :test
end

load File.expand_path('../bin/rails', __dir__)
