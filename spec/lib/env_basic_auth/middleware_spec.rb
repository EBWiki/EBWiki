# frozen_string_literal: true

require 'base64'
require 'rack/lint'
require 'rack/mock'
require_relative '../../../lib/env_basic_auth'

RSpec.describe EnvBasicAuth::Middleware do
  let(:inner_app) { ->(_env) { [200, { 'content-type' => 'text/plain' }, ['OK']] } }
  let(:enabled_settings) do
    EnvBasicAuth::Settings.new(enabled: true, username: 'reviewer', password: 'secret', realm: 'Preview')
  end

  def stack(settings)
    Rack::Lint.new(described_class.new(Rack::Lint.new(inner_app), settings: settings))
  end

  def get(app, path, user: nil, password: nil)
    headers = {}
    headers['HTTP_AUTHORIZATION'] = "Basic #{Base64.strict_encode64("#{user}:#{password}")}" if user
    Rack::MockRequest.new(app).get(path, headers)
  end

  context 'when disabled' do
    it 'passes every request through' do
      response = get(stack(EnvBasicAuth::Settings.disabled), '/cases')

      expect(response.status).to eq(200)
    end
  end

  context 'when enabled' do
    let(:app) { stack(enabled_settings) }

    it 'answers 401 with a Basic challenge when no login is sent' do
      response = get(app, '/')

      expect(response.status).to eq(401)
      expect(response.headers['www-authenticate']).to eq('Basic realm="Preview"')
      expect(response.headers['cache-control']).to eq('no-store')
    end

    it 'answers 401 for a wrong password' do
      expect(get(app, '/', user: 'reviewer', password: 'nope').status).to eq(401)
    end

    it 'answers 401 for a non-Basic scheme' do
      response = Rack::MockRequest.new(app).get('/', 'HTTP_AUTHORIZATION' => 'Bearer abc')

      expect(response.status).to eq(401)
    end

    it 'lets the right login through' do
      response = get(app, '/cases/1', user: 'reviewer', password: 'secret')

      expect(response.status).to eq(200)
      expect(response.body).to eq('OK')
    end

    it 'keeps the health check open' do
      expect(get(app, '/up').status).to eq(200)
    end
  end

  context 'when enabled without credentials' do
    it 'fails closed' do
      settings = EnvBasicAuth::Settings.new(enabled: true, username: '', password: '')

      expect(get(stack(settings), '/', user: '', password: '').status).to eq(401)
    end
  end
end
