# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'EnvBasicAuth on the Rails stack', type: :request do
  def https_env
    { 'HTTPS' => 'on', 'HTTP_X_FORWARDED_PROTO' => 'https' }
  end

  def authorize_rspec_basic
    credentials = ActionController::HttpAuthentication::Basic.encode_credentials(basic_user,
                                                                                 basic_password)
    https_env.merge('HTTP_AUTHORIZATION' => credentials)
  end

  context 'when BASIC_AUTH is enabled' do
    around do |example|
      with_env_basic_auth_settings(enabled_env_basic_auth_settings) { example.run }
    end

    it 'allows GET /up without credentials' do
      get '/up', headers: https_env

      expect(response).to have_http_status(:ok)
    end

    it 'allows HEAD /up without credentials' do
      head '/up', headers: https_env

      expect(response).to have_http_status(:ok)
    end

    %i[post put delete].each do |method|
      it "challenges #{method.to_s.upcase} /up without credentials" do
        public_send(method, '/up', headers: https_env)

        expect(response).to have_http_status(:unauthorized)
        expect(response.headers['www-authenticate']).to include('Basic realm="Spec"')
        expect(response.headers['cache-control']).to eq('no-store')
      end
    end

    it 'challenges other paths without credentials' do
      get '/health', headers: https_env

      expect(response).to have_http_status(:unauthorized)
      expect(response.headers['cache-control']).to eq('no-store')
    end

    it 'marks authorized responses private for shared caches' do
      get '/health', headers: authorize_rspec_basic

      expect(response).not_to have_http_status(:unauthorized)
      expect(response.headers['cache-control']).to start_with('private')
    end
  end

  context 'when BASIC_AUTH is disabled' do
    around do |example|
      with_env_basic_auth_settings(EnvBasicAuth::Settings.disabled) { example.run }
    end

    it 'serves /up and /health without a login' do
      get '/up', headers: https_env
      expect(response).to have_http_status(:ok)

      get '/health', headers: https_env
      expect(response).not_to have_http_status(:unauthorized)
    end

    it 'does not challenge POST /up before the router' do
      expect do
        post '/up', headers: https_env
      end.to raise_error(ActionController::RoutingError)
    end
  end

  it 'leaves staging on its own login middleware instead of EnvBasicAuth' do
    expect(EnvBasicAuth::SKIPPED_RAILS_ENVS).to include('staging')
    expect(Rails.root.join('config/environments/staging.rb').read).to include('StagingBasicAuth')
  end
end
