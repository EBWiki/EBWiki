# frozen_string_literal: true

require 'json'
require 'net/http'

# Writes staging admin login secrets to a Doppler config via the REST API.
class DopplerAccountsSecrets
  API_URI = URI('https://api.doppler.com/v3/configs/config/secrets').freeze
  TOKEN_ENV = 'DOPPLER_STG_ACCOUNTS_TOKEN'
  PROJECT_ENV = 'DOPPLER_ACCOUNTS_PROJECT'
  CONFIG_ENV = 'DOPPLER_ACCOUNTS_CONFIG'
  DEFAULT_PROJECT = 'ebwiki'
  DEFAULT_CONFIG = 'stg_accounts'
  # Names of the Doppler variables, not their values.
  ADMIN_EMAIL_VAR = 'STAGING_ADMIN_EMAIL'
  ADMIN_PASS_VAR = 'STAGING_ADMIN_PASSWORD'

  class Error < StandardError; end
  class MissingTokenError < Error; end
  class ApiError < Error; end

  def initialize(token: ENV.fetch(TOKEN_ENV, nil),
                 project: ENV.fetch(PROJECT_ENV, DEFAULT_PROJECT),
                 config: ENV.fetch(CONFIG_ENV, DEFAULT_CONFIG))
    @token = token
    @project = project
    @config = config
  end

  attr_reader :project, :config

  def write_admin_login(email:, password:)
    raise MissingTokenError, "Set #{TOKEN_ENV} before running this task." if @token.blank?

    response = post_secrets(
      ADMIN_EMAIL_VAR => email,
      ADMIN_PASS_VAR => password
    )
    return if response.is_a?(Net::HTTPSuccess)

    raise ApiError, "Doppler API request failed (HTTP #{response.code})."
  end

  private

  def post_secrets(secrets)
    Net::HTTP.start(API_URI.host, API_URI.port, use_ssl: true) do |http|
      http.request(doppler_request(secrets))
    end
  end

  def doppler_request(secrets)
    request = Net::HTTP::Post.new(API_URI)
    request['Authorization'] = "Bearer #{@token}"
    request['Content-Type'] = 'application/json'
    request.body = JSON.generate(project: @project, config: @config, secrets: secrets)
    request
  end
end
