# frozen_string_literal: true

Capybara.register_driver :selenium_chrome_headless do |app|
  options = Selenium::WebDriver::Chrome::Options.new
  options.add_argument('headless=new')
  options.add_argument('disable-gpu')
  options.add_argument('no-sandbox')
  options.add_argument('window-size=1400,900')

  # Chrome 158 rejects the wildcard origin Capybara sends when it clears storage between
  # tests ("* is not a valid URL"), and the failed reset leaves later specs on this driver.
  # Each test starts from a fresh database, so clearing browser storage is not needed.
  Capybara::Selenium::Driver.new(app, browser: :chrome, options: options,
                                      clear_local_storage: false, clear_session_storage: false)
end

Capybara.javascript_driver = :selenium_chrome_headless
