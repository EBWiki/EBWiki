# frozen_string_literal: true

# Cucumber runs the use cases in features/ against the app, the same way the
# RSpec feature specs do: rack-test driver, a clean database for each
# scenario, stubbed geocoding and no outside web requests.
ENV['RAILS_ENV'] ||= 'test'
ENV['PT_SILENCE_AR_COMPAT_WARNING'] = 'true'

require 'cucumber/rails'
require 'database_cleaner/active_record'
require 'paper_trail/frameworks/cucumber'
require 'webmock/cucumber'

require Rails.root.join('spec/support/geocoder')
require Rails.root.join('spec/support/case_photo_files')

ActionController::Base.allow_rescue = false
DatabaseCleaner.strategy = :deletion
Cucumber::Rails::Database.javascript_strategy = :deletion

# Rails loads routes lazily in tests, and Devise sets up Warden's session
# serializer only when they load. Load them now, or the first sign-in is
# stored in a form Devise can't read back.
Rails.application.reload_routes!
Warden.test_mode!
After { Warden.test_reset! }

World(FactoryBot::Syntax::Methods, Warden::Test::Helpers, CasePhotoFiles)
