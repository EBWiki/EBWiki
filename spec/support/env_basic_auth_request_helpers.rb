# frozen_string_literal: true

# Swaps EnvBasicAuth settings on the running Rails middleware stack for request specs.
module EnvBasicAuthRequestHelpers
  module_function

  def find_env_basic_auth_middleware(app)
    return app if app.is_a?(EnvBasicAuth::Middleware)

    return find_env_basic_auth_middleware(app.app) if app.respond_to?(:app) && app.app

    if defined?(Rack::URLMap) && app.is_a?(Rack::URLMap)
      app.apps.each_value do |mapped|
        found = find_env_basic_auth_middleware(mapped)
        return found if found
      end
    end

    nil
  end

  def with_env_basic_auth_settings(settings)
    middleware = find_env_basic_auth_middleware(Rails.application)
    raise 'EnvBasicAuth::Middleware is not in the stack' unless middleware

    prior_settings = middleware.instance_variable_get(:@settings)
    prior_check = middleware.instance_variable_get(:@check)
    apply_env_basic_auth_settings(middleware, settings)
    yield
  ensure
    if middleware && defined?(prior_settings)
      apply_env_basic_auth_settings(middleware, prior_settings)
      middleware.instance_variable_set(:@check, prior_check)
    end
  end

  def apply_env_basic_auth_settings(middleware, settings)
    middleware.instance_variable_set(:@settings, settings)
    middleware.instance_variable_set(
      :@check,
      EnvBasicAuth::CredentialCheck.new(username: settings.username, password: settings.password)
    )
  end

  def basic_user
    'basic_spec_user'
  end

  def basic_password
    'basic_spec_secret'
  end

  def enabled_env_basic_auth_settings
    EnvBasicAuth::Settings.new(
      enabled: true,
      username: basic_user,
      password: basic_password,
      realm: 'Spec'
    )
  end
end

RSpec.configure do |config|
  config.include EnvBasicAuthRequestHelpers, type: :request
end
