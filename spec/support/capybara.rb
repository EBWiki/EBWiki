# frozen_string_literal: true

require 'capybara/selenium/driver'

# Capybara 3.40 resets a Chrome session with the CDP call
# Storage.clearDataForOrigin(origin: '*'). Chrome 158 rejects '*' with
# "invalid argument: * is not a valid URL", which fails every system example
# in teardown. Clear cookies browser-wide and storage for the app server's
# origin instead.
module ChromeStorageResetFix
  WILDCARD_CLEAR = 'Storage.clearDataForOrigin'

  private

  def execute_cdp(cmd, params = {})
    return super unless cmd == WILDCARD_CLEAR && params[:origin] == '*'

    super('Network.clearBrowserCookies')
    origin = Capybara.current_session.server&.base_url
    super(cmd, params.merge(origin: origin)) if origin
  end
end

Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeStorageResetFix)

Capybara.register_driver :headless_chrome do |app|
  options = Selenium::WebDriver::Chrome::Options.new
  options.add_argument('headless=new')
  options.add_argument('disable-gpu')
  options.add_argument('no-sandbox')
  options.add_argument('disable-dev-shm-usage')
  options.add_argument('window-size=1280,900')

  Capybara::Selenium::Driver.new(app, browser: :chrome, options: options)
end

Capybara.javascript_driver = :headless_chrome
Capybara.default_max_wait_time = 15

module EbwikiCapybara
  module_function

  def quit_selenium_sessions!
    Capybara.send(:session_pool).each_value(&:quit)
  end
end

RSpec.configure do |config|
  config.before(:each, type: :system) do
    driven_by :headless_chrome
  end

  config.around(:each, type: :system) do |example|
    WebMock.disable_net_connect!(allow_localhost: true)
    example.run
  ensure
    WebMock.disable_net_connect!(allow_localhost: true)
    EbwikiCapybara.quit_selenium_sessions!
    Capybara.reset_sessions!
    WebMock.disable_net_connect!
  end

  config.after(:suite) do
    WebMock.disable_net_connect!(allow_localhost: true)
    EbwikiCapybara.quit_selenium_sessions!
    Capybara.reset_sessions!
    WebMock.disable_net_connect!
  end
end
