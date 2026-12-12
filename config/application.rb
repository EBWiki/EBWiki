# frozen_string_literal: true

require_relative 'boot'

require 'logger'
require 'rails/all'

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

require_relative '../lib/env_basic_auth'

module EBWiki
  class Application < Rails::Application
    # Initialize configuration defaults for Rails 8.1
    config.load_defaults 8.1

    # Use structure.sql instead of schema.rb for database schema
    config.active_record.schema_format = :sql

    # Optional HTTP Basic auth for any deployment, switched on by BASIC_AUTH_ENABLED.
    # See lib/env_basic_auth.rb.
    config.middleware.insert_before 0, EnvBasicAuth::Middleware,
                                    **EnvBasicAuth.middleware_options

    # Settings in config/environments/* take precedence over those specified here.
    # Application configuration can go into files in config/initializers
    # -- all .rb files in that directory are automatically loaded after loading
    # the framework and any gems in your application.
  end
end
