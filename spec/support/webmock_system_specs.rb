# frozen_string_literal: true

# System specs drive Chrome through chromedriver on 127.0.0.1 and serve the app from a local
# Capybara server, so they need localhost connections. Every other spec keeps all real
# connections blocked. Set before each example, so one spec's setting never leaks into the next.
RSpec.configure do |config|
  config.before(:each) do |example|
    next if example.metadata[:webmock_verify_teardown]

    WebMock.disable_net_connect!(allow_localhost: example.metadata[:type] == :system)
  end
end
