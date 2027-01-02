# frozen_string_literal: true

# One line per boot listing the outside services this process is wired to, so a
# later crash can be checked against the connections it actually had. Hosts and
# on/off flags only: no credentials, and no connection is opened here.
Rails.application.config.after_initialize do
  next if Rails.env.test?

  db = ActiveRecord::Base.connection_db_config
  smtp = ActionMailer::Base.smtp_settings[:address]
  redis = ENV['REDIS_URL'].present? ? 'on' : 'off'
  tracker = ENV['ROLLBAR_ACCESS_TOKEN'].present? ? 'on' : 'off'
  rev = ENV['DEPLOY_REV'].presence || ENV['RAILWAY_GIT_COMMIT_SHA'].presence

  Rails.logger.info(
    "[boot] connections db=#{db.adapter}@#{db.host || 'local'} redis=#{redis} " \
    "s3=#{EBWiki::CarrierWaveStorage.active_bucket_label} smtp=#{smtp.presence || 'unset'} " \
    "error_tracker=#{tracker} rev=#{rev || 'unknown'}"
  )
rescue StandardError => e
  Rails.logger.warn("[boot] connection map unavailable: #{e.class}")
end
