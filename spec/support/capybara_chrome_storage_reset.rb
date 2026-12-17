# frozen_string_literal: true

require 'capybara'

# Capybara 3.40.0 resets a Chrome session by calling the DevTools command
# Storage.clearDataForOrigin with origin "*". Chrome 158 rejects that origin
# ("invalid argument: * is not a valid URL"), so every Chrome system spec errors in teardown
# and the failed reset leaves the Selenium driver selected for the specs that run after it.
#
# This replaces only that one call: cookies are cleared for every site with
# Network.clearBrowserCookies, and stored data is cleared for each Capybara server's origin.
#
# Upstream report: https://github.com/teamcapybara/capybara/issues/2865
# Only CaseMapChromeDriver uses it, and only on Capybara 3.40.0 and older, so a Capybara upgrade
# drops it. No driver is patched globally.
module CapybaraChromeStorageReset
  WILDCARD_ORIGIN = '*'
  LAST_AFFECTED_VERSION = Gem::Version.new('3.40.0')

  # @param version [String] the Capybara version in use
  # @return [Boolean] whether that version still sends the wildcard origin
  def self.needed?(version = Capybara::VERSION)
    Gem::Version.new(version) <= LAST_AFFECTED_VERSION
  end

  def execute_cdp(cmd, params = {})
    return super unless cmd == 'Storage.clearDataForOrigin' && params[:origin] == WILDCARD_ORIGIN

    super('Network.clearBrowserCookies')
    CapybaraChromeStorageReset.server_origins.each do |origin|
      super(cmd, params.merge(origin:))
    end
    nil
  end

  # @return [Array<String>] the origins of the servers Capybara started, without starting any
  def self.server_origins
    Capybara.send(:session_pool).values.filter_map(&:server).map do |server|
      "http://#{server.host}:#{server.port}"
    end.uniq
  end
end
