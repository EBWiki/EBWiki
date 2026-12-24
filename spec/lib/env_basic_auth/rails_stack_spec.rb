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

  it 'stays off in the test environment' do
    expect(EnvBasicAuth::Settings.from_env).not_to be_enabled
  end
end
