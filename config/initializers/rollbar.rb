# frozen_string_literal: true

require 'rollbar/rails'
require 'rollbar/logger'

# Same release identifier that /up and the page footer use, so a report can be
# matched to the commit that produced it.
deploy_rev = ENV['DEPLOY_REV'].presence || ENV['RAILWAY_GIT_COMMIT_SHA'].presence

Rollbar.configure do |config|
  # Without configuration, Rollbar is enabled in all environments.
  # To disable in specific environments, set config.enabled=false.

  config.access_token = ENV.fetch('ROLLBAR_ACCESS_TOKEN', nil)

  config.environment = ENV.fetch('ROLLBAR_ENV', nil).presence || Rails.env

  # Disable in local environments (development and test)
  config.enabled = false if Rails.env.local?

  # Without a token nothing can be sent. Disabling keeps the app honest: the
  # boot line below then says the tracker is off instead of reporting failures
  # nobody reads.
  config.enabled = false if config.access_token.blank?

  # Carried on every report, so an error shows which release it belongs to.
  config.custom_data_method = -> { { deploy_rev: deploy_rev, rails_env: Rails.env } }

  config.exception_level_filters['ActionController::RoutingError'] = 'ignore'

  config.exception_level_filters.merge!('ActionController::RoutingError' => ->(_error) { 'ignore' })

  # By default, Rollbar will try to call the `current_user` controller method
  # to fetch the logged-in user object, and then call that object's `id`,
  # `username`, and `email` methods to fetch those properties. To customize:
  # config.person_method = "my_current_user"
  # config.person_id_method = "my_id"
  # config.person_username_method = "my_username"
  # config.person_email_method = "my_email"

  # If you want to attach custom data to all exception and message reports,
  # provide a lambda like the following. It should return a hash.
  # config.custom_data_method = lambda { {some_key: "some_value" } }

  # Add exception class names to the exception_level_filters hash to
  # change the level that exception is reported at. Note that if an exception
  # has already been reported and logged the level will need to be changed
  # via the rollbar interface.
  # Valid levels: 'critical', 'error', 'warning', 'info', 'debug', 'ignore'
  # 'ignore' will cause the exception to not be reported at all.
  # config.exception_level_filters.merge!('MyCriticalException' => 'critical')
  #
  # You can also specify a callable, which will be called with the exception instance.
  # config.exception_level_filters.merge!('MyCriticalException' => lambda { |e| 'critical' })

  # Enable asynchronous reporting (uses girl_friday or Threading if girl_friday
  # is not installed)
  # config.use_async = true
  # Supply your own async handler:
  # config.async_handler = Proc.new { |payload|
  #  Thread.new { Rollbar.process_payload_safely(payload) }
  # }

  # Enable asynchronous reporting (using sucker_punch)
  # config.use_sucker_punch

  # Enable delayed reporting (using Sidekiq)
  # config.use_sidekiq
  # You can supply custom Sidekiq options:
  # config.use_sidekiq 'queue' => 'my_queue'
end

# One boot line, so the log states whether reports can actually be sent and for
# which release. A deploy that cannot report errors is then visible immediately.
Rails.logger.info(
  "[boot] error_tracker=rollbar enabled=#{Rollbar.configuration.enabled} " \
  "env=#{Rollbar.configuration.environment} rev=#{deploy_rev || 'unknown'}"
)
