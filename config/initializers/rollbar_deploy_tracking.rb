# frozen_string_literal: true

require 'net/http'
require 'json'

# Registers each boot with the error tracker as a deploy, so a report names the
# release behind it. Background and best effort: a failed call never raises into
# the app, and an unset token or revision simply skips.
Rails.application.config.after_initialize do
  next unless Rollbar.configuration.enabled
  next if ENV['ROLLBAR_DEPLOY_TRACKING'] == 'false'

  rev = ENV['DEPLOY_REV'].presence || ENV['RAILWAY_GIT_COMMIT_SHA'].presence
  next if rev.blank?

  token = ENV.fetch('ROLLBAR_ACCESS_TOKEN', nil)
  environment = Rollbar.configuration.environment.to_s

  Thread.new do
    uri = URI('https://api.rollbar.com/api/1/deploy/')
    body = {
      environment: environment,
      revision: rev,
      local_username: ENV['DEPLOY_USER'].presence || 'railway'
    }

    headers = { 'Content-Type' => 'application/json', 'X-Rollbar-Access-Token' => token }
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true,
                                                   open_timeout: 5, read_timeout: 5) do |http|
      http.post(uri.path, body.to_json, headers)
    end

    Rails.logger.info("[boot] deploy recorded rev=#{rev} status=#{response.code}")
  rescue StandardError => e
    Rails.logger.warn("[boot] deploy not recorded rev=#{rev}: #{e.class}")
  end
end
