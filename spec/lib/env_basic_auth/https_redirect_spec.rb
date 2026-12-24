# frozen_string_literal: true

require 'rails_helper'

# Builds a stack shaped like production's: force_ssl adds ActionDispatch::SSL
# ahead of Rack::Sendfile, and EnvBasicAuth.install places the login between them.
module EnvBasicAuthHttpsRedirectHelpers
  ENABLED_ENV = {
    'BASIC_AUTH_ENABLED' => 'true',
    'BASIC_AUTH_USERNAME' => 'ebwiki',
    'BASIC_AUTH_PASSWORD' => 'correct horse'
  }.freeze

  INNER_APP = ->(_env) { [200, { 'content-type' => 'text/plain' }, ['case page']] }

  def production_like_app
    stack = ActionDispatch::MiddlewareStack.new do |middleware|
      middleware.use ActionDispatch::SSL, ssl_default_redirect_status: 308
      middleware.use Rack::Sendfile
    end
    proxy = Rails::Configuration::MiddlewareStackProxy.new
    EnvBasicAuth.install(proxy, ENABLED_ENV, rails_env: 'production')
    proxy.merge_into(stack).build(INNER_APP)
  end

  def request_page(url, credentials: nil)
    headers = {}
    headers['HTTP_AUTHORIZATION'] = "Basic #{[credentials.join(':')].pack('m0')}" if credentials
    production_like_app.call(Rack::MockRequest.env_for(url, headers))
  end
end

RSpec.describe 'EnvBasicAuth behind the HTTPS redirect' do
  include EnvBasicAuthHttpsRedirectHelpers

  it 'sends a plain HTTP visitor to HTTPS before asking for a login' do
    status, headers, = request_page('http://example.org/cases')

    expect(status).to eq(301)
    expect(headers['location']).to eq('https://example.org/cases')
    expect(headers).not_to have_key('www-authenticate')
  end

  it 'asks for a login over HTTPS' do
    status, headers, = request_page('https://example.org/cases')

    expect(status).to eq(401)
    expect(headers['www-authenticate']).to eq('Basic realm="EBWiki"')
  end

  it 'serves the page over HTTPS with the right login' do
    status, _headers, body = request_page('https://example.org/cases',
                                          credentials: ['ebwiki', 'correct horse'])

    expect(status).to eq(200)
    expect(body.to_a.join).to eq('case page')
  end
end
