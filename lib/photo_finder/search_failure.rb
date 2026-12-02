# frozen_string_literal: true

require 'httparty'
require 'json'
require 'openssl'
require 'socket'
require 'timeout'

module PhotoFinder
  # Records a failed photo search so an outage or an API change shows up in
  # the logs and in Rollbar, instead of looking like "no photo found".
  #
  # Only network, HTTP and parsing errors count as expected. A search client
  # rescues EXPECTED_ERRORS, calls .error, and returns no results for that
  # source. Any other error is a bug and is left to raise.
  module SearchFailure
    EXPECTED_ERRORS = [
      HTTParty::Error,
      Timeout::Error,
      SocketError,
      SystemCallError,
      OpenSSL::SSL::SSLError,
      JSON::ParserError
    ].freeze

    module_function

    # A request that raised one of EXPECTED_ERRORS.
    def error(source, error)
      Rails.logger.warn(
        "[PhotoFinder] #{source} search failed: #{error.class}: #{error.message}"
      )
      Rollbar.warning(error, photo_finder_source: source)
    end

    # A request that came back with a non-success HTTP status.
    def http_status(source, status)
      message = "[PhotoFinder] #{source} search returned HTTP #{status}"
      Rails.logger.warn(message)
      Rollbar.warning(message, photo_finder_source: source, http_status: status)
    end
  end
end
