# frozen_string_literal: true

# Devise tells Warden how to keep a signed-in user when the routes load, and Rails loads them on
# the first request. Load them first, so login_as works in whichever example runs first.
RSpec.configure do |config|
  config.before(:each, type: :system) { Rails.application.reload_routes_unless_loaded }
end
