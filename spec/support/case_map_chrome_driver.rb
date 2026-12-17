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
# Chrome resolves no host name but localhost, so pages can load only from the Capybara server.
# The layout loads CKEditor from its CDN in a blocking script tag, and WebMock cannot stop
# requests Chrome makes, so a slow CDN could otherwise stall the map specs even when the map
# works. A request to any other host fails at once instead.
#
# @example
#   CaseMapChromeDriver.register
#   driven_by CaseMapChromeDriver::NAME
class CaseMapChromeDriver < Capybara::Selenium::Driver
  NAME = :case_map_headless_chrome
  WINDOW_SIZE = [1280, 800].freeze
  # Every host name fails to resolve except localhost. Addresses such as 127.0.0.1, where the
  # Capybara server listens, are never looked up, so they still work.
  # @see https://chromium.googlesource.com/chromium/src/+/main/net/dns/README.md
  LOCAL_ONLY_HOST_RULES = 'MAP * ~NOTFOUND, EXCLUDE localhost'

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
    options.add_argument("--host-resolver-rules=#{LOCAL_ONLY_HOST_RULES}")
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
