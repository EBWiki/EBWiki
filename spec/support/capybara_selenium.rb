# frozen_string_literal: true

require 'selenium-webdriver'
require 'capybara/selenium/driver'

Capybara.register_driver :selenium_chrome_headless do |app|
  options = Selenium::WebDriver::Chrome::Options.new
  options.add_argument('--headless=new')
  options.add_argument('--disable-gpu')
  options.add_argument('--no-sandbox')
  options.add_argument('--window-size=1400,900')

  Capybara::Selenium::Driver.new(app, browser: :chrome, options: options)
end

Capybara.javascript_driver = :selenium_chrome_headless

# Capybara 3.40 clears browser data on reset with
# Storage.clearDataForOrigin(origin: '*'). Chrome 158 rejects the wildcard
# ("* is not a valid URL"), and the failed reset leaves later specs on this
# driver. Clear cookies instead; each test already starts from a fresh database.
module ChromeWildcardStorageClear
  private

  def execute_cdp(cmd, params = {})
    return super unless cmd == 'Storage.clearDataForOrigin' && params[:origin] == '*'

    super('Network.clearBrowserCookies')
  end
end

Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeWildcardStorageClear)
