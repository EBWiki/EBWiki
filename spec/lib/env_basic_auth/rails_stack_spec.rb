# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'EnvBasicAuth in the Rails middleware stack' do
  it 'is installed so any environment can switch it on' do
    expect(Rails.application.middleware.middlewares).to include(EnvBasicAuth::Middleware)
  end

  it 'sits just before Rack::Sendfile, after any HTTPS redirect' do
    names = Rails.application.middleware.middlewares.map(&:klass)
    expect(names.index(EnvBasicAuth::Middleware)).to eq(names.index(Rack::Sendfile) - 1)
  end

  # With BASIC_AUTH_ENABLED unset, as in CI, this shows the login is off.
  it 'carries the settings this environment asked for' do
    installed = Rails.application.middleware.middlewares.find { |m| m == EnvBasicAuth::Middleware }
    settings = installed.args.last.fetch(:settings)

    expect(settings.enabled?).to eq(EnvBasicAuth::Settings.from_env.enabled?)
  end
end
