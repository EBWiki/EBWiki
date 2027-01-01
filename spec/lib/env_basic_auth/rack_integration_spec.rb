# frozen_string_literal: true

require 'rack/builder'
require 'rack/test'
require_relative '../../../lib/env_basic_auth'

# Builds a whole Rack app from environment variables, the way a deploy does.
RSpec.describe 'EnvBasicAuth in a Rack stack' do
  include Rack::Test::Methods

  let(:env_vars) do
    { 'BASIC_AUTH_ENABLED' => 'true', 'BASIC_AUTH_USERNAME' => 'reviewer',
      'BASIC_AUTH_PASSWORD' => 'secret' }
  end

  def app
    options = EnvBasicAuth.middleware_options(env_vars)
    Rack::Builder.new do
      use EnvBasicAuth::Middleware, **options
      map('/up') { run ->(_env) { [200, { 'content-type' => 'text/plain' }, ['healthy']] } }
      run ->(_env) { [200, { 'content-type' => 'text/html' }, ['<h1>EBWiki</h1>']] }
    end.to_app
  end

  it 'challenges an anonymous visitor' do
    get 'https://example.org/'

    expect(last_response.status).to eq(401)
    expect(last_response.headers['www-authenticate']).to eq('Basic realm="EBWiki"')
  end

  it 'serves the page after login' do
    basic_authorize 'reviewer', 'secret'
    get 'https://example.org/'

    expect(last_response.status).to eq(200)
    expect(last_response.body).to include('EBWiki')
  end

  it 'sends a plain-HTTP visitor to HTTPS first' do
    get 'http://example.org/cases'

    expect(last_response.status).to eq(301)
    expect(last_response.headers['location']).to eq('https://example.org/cases')
  end

  it 'keeps GET on the health check reachable for the platform' do
    get '/up'

    expect(last_response.status).to eq(200)
    expect(last_response.body).to eq('healthy')
  end

  it 'challenges POST on the health check when auth is on' do
    post 'https://example.org/up'

    expect(last_response.status).to eq(401)
  end

  context 'when the switch is off' do
    let(:env_vars) { { 'BASIC_AUTH_USERNAME' => 'reviewer', 'BASIC_AUTH_PASSWORD' => 'secret' } }

    it 'serves the page with no login' do
      get '/'

      expect(last_response.status).to eq(200)
    end
  end
end
