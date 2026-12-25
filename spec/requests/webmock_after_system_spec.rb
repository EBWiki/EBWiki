# frozen_string_literal: true

require 'rails_helper'
require 'net/http'

# Lives under spec/requests/ so the teardown check is not inferred as type: :system.
# Order is defined: the system primer runs first and Capybara's ensure must restore
# full WebMock blocking before the second example's `before` hooks are skipped.
RSpec.describe 'WebMock after system examples', order: :defined do
  it 'runs a system example so Capybara hooks execute', type: :system do
    visit root_path
    expect(page).to have_current_path(root_path, ignore_query: true)
  ensure
    # Reset driver after system examples so later feature specs stay on rack_test.
    Capybara.current_driver = Capybara.default_driver
  end

  it 'blocks non-localhost HTTP after system teardown', type: :request,
                                                        webmock_verify_teardown: true do
    expect(WebMock.net_connect_allowed?).to be(false)

    expect do
      Net::HTTP.get(URI('https://example.com/'))
    end.to raise_error(WebMock::NetConnectNotAllowedError)

    expect do
      Net::HTTP.get(URI('http://127.0.0.1:9/'))
    end.to raise_error(WebMock::NetConnectNotAllowedError)
  end
end
