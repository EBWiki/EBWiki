# frozen_string_literal: true

require 'base64'
require 'rack/lint'
require 'rack/mock'
require_relative '../../../lib/env_basic_auth'

RSpec.describe EnvBasicAuth::Middleware do
  let(:inner_app) { ->(_env) { [200, { 'content-type' => 'text/plain' }, ['OK']] } }
  let(:enabled_settings) do
    EnvBasicAuth::Settings.new(enabled: true, username: 'reviewer', password: 'secret',
                               realm: 'Preview')
  end

  # Real servers set HTTP_HOST from the request line; Rack::MockRequest only
  # sets SERVER_NAME and SERVER_PORT, so copy them in the way a server would.
  def with_host_header(app)
    lambda do |env|
      env['HTTP_HOST'] ||= "#{env['SERVER_NAME']}:#{env['SERVER_PORT']}"
      app.call(env)
    end
  end

  def stack(settings)
    with_host_header(Rack::Lint.new(described_class.new(Rack::Lint.new(inner_app),
                                                        settings: settings)))
  end

  # Requests go over HTTPS unless a full http:// URL is given.
  def rack_get(app, path, user: nil, password: nil)
    headers = {}
    headers['HTTP_AUTHORIZATION'] = "Basic #{Base64.strict_encode64("#{user}:#{password}")}" if user
    url = path.start_with?('http') ? path : "https://example.org#{path}"
    Rack::MockRequest.new(app).get(url, headers)
  end

  context 'when disabled' do
    it 'passes every request through' do
      response = rack_get(stack(EnvBasicAuth::Settings.disabled), '/cases')

      expect(response.status).to eq(200)
    end
  end

  context 'when enabled' do
    let(:app) { stack(enabled_settings) }

    it 'answers 401 with a Basic challenge when no login is sent' do
      response = rack_get(app, '/')

      expect(response.status).to eq(401)
      expect(response.headers['www-authenticate']).to eq('Basic realm="Preview"')
      expect(response.headers['cache-control']).to eq('no-store')
    end

    it 'answers 401 for a wrong password' do
      expect(rack_get(app, '/', user: 'reviewer', password: 'nope').status).to eq(401)
    end

    it 'answers 401 for a non-Basic scheme' do
      response = Rack::MockRequest.new(app).get('https://example.org/',
                                                'HTTP_AUTHORIZATION' => 'Bearer abc')

      expect(response.status).to eq(401)
    end

    it 'lets the right login through' do
      response = rack_get(app, '/cases/1', user: 'reviewer', password: 'secret')

      expect(response.status).to eq(200)
      expect(response.body).to eq('OK')
    end

    describe 'shared caches' do
      def cache_control(downstream, settings: enabled_settings, path: '/cases',
                        name: 'cache-control')
        answer = downstream ? { name => downstream } : {}
        inner = ->(_env) { [200, answer, ['OK']] }
        app = with_host_header(described_class.new(inner, settings: settings))
        headers = rack_get(app, path, user: 'reviewer', password: 'secret').headers
        headers.to_h.select { |key, _| key.casecmp?('cache-control') }.values
      end

      it 'makes a public answer private and keeps its lifetime' do
        expect(cache_control('public, max-age=172800, s-maxage=60, immutable'))
          .to eq(['private, max-age=172800, immutable'])
      end

      it 'replaces the header however the app spells its name' do
        expect(cache_control('public, max-age=3600', name: 'Cache-Control'))
          .to eq(['private, max-age=3600'])
      end

      it 'marks an answer with no cache header private' do
        expect(cache_control(nil)).to eq(['private'])
      end

      it 'does not repeat private' do
        expect(cache_control('max-age=0, private, must-revalidate'))
          .to eq(['private, max-age=0, must-revalidate'])
      end

      it 'leaves the health check and a switched-off login alone' do
        expect(cache_control('public', path: '/up')).to eq(['public'])
        expect(cache_control('public', settings: EnvBasicAuth::Settings.disabled)).to eq(['public'])
      end
    end

    it 'keeps GET on the health check open' do
      expect(rack_get(app, '/up').status).to eq(200)
    end

    it 'keeps HEAD on the health check open' do
      head_app = with_host_header(
        described_class.new(
          Rack::Lint.new(lambda { |env|
            [200, { 'content-type' => 'text/plain' }, env['REQUEST_METHOD'] == 'HEAD' ? [] : ['OK']]
          }),
          settings: enabled_settings
        )
      )
      expect(Rack::MockRequest.new(head_app).head('https://example.org/up').status).to eq(200)
    end

    it 'keeps GET on the health check open over plain HTTP' do
      expect(rack_get(app, 'http://example.org/up').status).to eq(200)
    end

    %w[POST PUT DELETE].each do |method|
      it "challenges #{method} on the health check" do
        response = Rack::MockRequest.new(app).public_send(method.downcase, 'https://example.org/up')

        expect(response.status).to eq(401)
        expect(response.headers['www-authenticate']).to eq('Basic realm="Preview"')
      end
    end
  end

  context 'when enabled and the request is plain HTTP' do
    let(:app) { stack(enabled_settings) }

    it 'sends a GET to HTTPS before asking for a login' do
      response = rack_get(app, 'http://example.org/cases?page=2')

      expect(response.status).to eq(301)
      expect(response.headers['location']).to eq('https://example.org/cases?page=2')
      expect(response.headers).not_to have_key('www-authenticate')
    end

    it 'keeps the method of a POST with a 308' do
      response = Rack::MockRequest.new(app).post('http://example.org/cases', input: 'title=x')

      expect(response.status).to eq(308)
      expect(response.headers['location']).to eq('https://example.org/cases')
    end

    it 'redirects even when the login is right, so the password is never accepted over HTTP' do
      expect(rack_get(app, 'http://example.org/', user: 'reviewer', password: 'secret').status).to eq(301)
    end

    it 'trusts X-Forwarded-Proto from a proxy that ended TLS' do
      response = Rack::MockRequest.new(app).get('http://example.org/',
                                                'HTTP_X_FORWARDED_PROTO' => 'https')

      expect(response.status).to eq(401)
    end

    it 'keeps the request\'s own host when a forwarded header names another one' do
      response = Rack::MockRequest.new(app).get('http://example.org/cases',
                                                'HTTP_X_FORWARDED_HOST' => 'evil.example')

      expect(response.headers['location']).to eq('https://example.org/cases')
    end

    it 'refuses with 400 instead of redirecting when the request has no usable host' do
      env = Rack::MockRequest.env_for('http://example.org/cases', 'HTTP_HOST' => '',
                                                                  'SERVER_NAME' => '')
      status, headers, = described_class.new(inner_app, settings: enabled_settings).call(env)

      expect(status).to eq(400)
      expect(headers).not_to have_key('location')
      expect(headers).not_to have_key('www-authenticate')
    end

    it 'refuses with 400 when the request has no Host header at all' do
      env = Rack::MockRequest.env_for('http://example.org/cases')
      env.delete('HTTP_HOST')
      status, headers, = described_class.new(inner_app, settings: enabled_settings).call(env)

      expect(status).to eq(400)
      expect(headers).not_to have_key('location')
    end

    it 'drops the port from the redirect host' do
      response = rack_get(app, 'http://example.org:8080/cases')

      expect(response.headers['location']).to eq('https://example.org/cases')
    end
  end

  context 'when answering HEAD requests' do
    let(:app) { stack(enabled_settings) }

    it 'sends the HTTPS redirect with no body' do
      response = Rack::MockRequest.new(app).head('http://example.org/')

      expect(response.status).to eq(301)
      expect(response.body).to eq('')
    end

    it 'sends the 401 with no body' do
      response = Rack::MockRequest.new(app).head('https://example.org/')

      expect(response.status).to eq(401)
      expect(response.body).to eq('')
    end
  end

  context 'when enabled without credentials' do
    it 'fails closed' do
      settings = EnvBasicAuth::Settings.new(enabled: true, username: '', password: '')

      expect(rack_get(stack(settings), '/', user: '', password: '').status).to eq(401)
    end
  end
end
