# frozen_string_literal: true

require 'rack/sendfile'
require_relative '../../../lib/env_basic_auth'

RSpec.describe EnvBasicAuth, '.install' do
  # Records insert_before calls the way config.middleware would.
  let(:middleware_config) do
    Class.new do
      attr_reader :inserted

      def initialize
        @inserted = []
      end

      def insert_before(target, klass, **options)
        @inserted << [target, klass, options]
      end
    end.new
  end

  let(:env) { { 'BASIC_AUTH_ENABLED' => 'true', 'BASIC_AUTH_USERNAME' => 'u', 'BASIC_AUTH_PASSWORD' => 'p' } }

  it 'adds the login just before Rack::Sendfile, after any HTTPS redirect' do
    described_class.install(middleware_config, env, rails_env: 'production')

    target, klass, options = middleware_config.inserted.fetch(0)
    expect([target, klass]).to eq([Rack::Sendfile, EnvBasicAuth::Middleware])
    expect(options.fetch(:settings)).to be_enabled
  end

  it 'skips staging, which has its own login' do
    described_class.install(middleware_config, env, rails_env: 'staging')

    expect(middleware_config.inserted).to be_empty
  end

  it 'still installs in development and test, where it stays off unless switched on' do
    %w[development test].each { |name| described_class.install(middleware_config, {}, rails_env: name) }

    expect(middleware_config.inserted.size).to eq(2)
    expect(middleware_config.inserted.map { |*, options| options.fetch(:settings) }).to all(satisfy { |s| !s.enabled? })
  end
end
