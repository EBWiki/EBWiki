# frozen_string_literal: true

require 'capybara/selenium/driver'
require_relative 'capybara_chrome_storage_reset'
require_relative 'chrome_locator'

# The headless Chrome driver the case map system specs run in.
#
# It is registered under its own name, so the map's browser setup does not change the drivers
# other specs use. It starts the Chrome binary that ChromeLocator found, so the browser the specs
# check for is the browser they run, and it carries the storage reset fix from
# CapybaraChromeStorageReset for this driver alone.
#
# Chrome resolves no host but localhost and the Capybara server's address, so pages can load
# only from the Capybara server.
# The layout loads CKEditor from its CDN in a blocking script tag, and WebMock cannot stop
# requests Chrome makes, so a slow CDN could otherwise stall the map specs even when the map
# works. A request to any other host fails at once instead.
#
# Chrome keeps every console message, so BrowserConsoleErrors can check that a page ran without
# script errors.
#
# @example
#   CaseMapChromeDriver.register
#   driven_by CaseMapChromeDriver::NAME
class CaseMapChromeDriver < Capybara::Selenium::Driver
  NAME = :case_map_headless_chrome
  WINDOW_SIZE = [1280, 800].freeze
  # Chrome's rules for what each host resolves to. The rules match IP addresses as well as names,
  # so the address the Capybara server listens on is excluded along with localhost.
  # MAP_EVIDENCE_HOSTS, unset in CI, names further hosts (comma separated) that a screenshot run
  # may reach, so a picture can show the real map tiles.
  # @see https://chromium.googlesource.com/chromium/src/+/main/net/dns/README.md
  def self.local_only_host_rules(server_host: Capybara.server_host,
                                 also: ENV.fetch('MAP_EVIDENCE_HOSTS', '').split(','))
    hosts = ['localhost', server_host, *also].uniq
    ['MAP * ~NOTFOUND', *hosts.map { |host| "EXCLUDE #{host}" }].join(', ')
  end

  # Registers the driver with Capybara under {NAME}.
  #
  # @param locator [#path] where to find Chrome; a nil path leaves the choice to Selenium
  # @return [void]
  def self.register(locator: ChromeLocator.new)
    Capybara.register_driver(NAME) { |app| build(app, locator:) }
  end

  # @param app [#call] the Rack app under test
  # @param locator [#path]
  # @return [CaseMapChromeDriver]
  def self.build(app, locator:)
    options = Selenium::WebDriver::Chrome::Options.new
    options.add_argument('--headless')
    options.add_argument("--window-size=#{WINDOW_SIZE.join(',')}")
    options.add_argument("--host-resolver-rules=#{local_only_host_rules}")
    options.logging_prefs = { browser: 'ALL' }
    options.binary = locator.path if locator.path
    new(app, browser: :chrome, options:)
  end

  private

  # Capybara adds its Chrome support to each driver when the browser starts. The storage reset
  # fix goes on after it, so its execute_cdp runs first and hands every other command on.
  def specialize_driver
    super
    extend CapybaraChromeStorageReset if CapybaraChromeStorageReset.needed?
  end
end

CaseMapChromeDriver.register
