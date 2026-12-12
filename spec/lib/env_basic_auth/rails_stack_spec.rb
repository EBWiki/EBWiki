# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'EnvBasicAuth in the Rails middleware stack' do
  it 'is installed so any environment can switch it on' do
    expect(Rails.application.middleware.middlewares).to include(EnvBasicAuth::Middleware)
  end

  it 'stays off in the test environment' do
    expect(EnvBasicAuth::Settings.from_env).not_to be_enabled
  end
end
