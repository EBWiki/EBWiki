# frozen_string_literal: true

# Loads a config/environments/*.rb file inside the test process and returns the
# settings it assigns, without touching the running test application.
#
#   settings = EnvironmentConfigReader.read('config/environments/staging.rb',
#                                           env: { 'REDIS_URL' => 'redis://...' })
#   settings.cache_store                     # => [:redis_cache_store, { ... }]
#   settings.action_controller.asset_host    # => nil
#
# The file runs against stand-ins for `Rails` and `Bullet`, so its
# `config.*` assignments are recorded instead of applied. ENV keys passed in
# `env` are set only while the file runs (a nil value unsets the key).
class EnvironmentConfigReader
  # Records `config.a.b = value` chains. Reading a setting that was never
  # assigned returns a nested recorder; calls with arguments
  # (`config.middleware.insert_before 0, Foo`) are accepted and ignored.
  class Recorder
    def initialize
      @values = {}
    end

    # True only when the file assigned this setting (even to nil).
    def assigned?(name)
      @values.key?(name.to_sym) && !@values[name.to_sym].is_a?(Recorder)
    end

    def method_missing(name, *args)
      key = name.to_s
      return super if key.start_with?('to_')
      return @values[key.delete_suffix('=').to_sym] = args.first if key.end_with?('=')
      return nil unless args.empty?

      @values.fetch(name) { @values[name] = Recorder.new }
    end

    def respond_to_missing?(name, include_private = false)
      @values.key?(name.to_sym) || super
    end
  end

  # Minimal stand-in for Rails.application: `configure` runs the block with
  # `config` bound to a recorder.
  class FakeApplication
    attr_reader :config

    def initialize
      @config = Recorder.new
    end

    def configure(&)
      instance_eval(&)
    end
  end

  def self.read(path, env: {})
    new(path, env:).read
  end

  def initialize(path, env: {})
    @path = Rails.root.join(path)
    @env = env
  end

  def read
    application = FakeApplication.new
    with_env { sandbox(application).module_eval(@path.read, @path.to_s, 1) }
    application.config
  end

  private

  def sandbox(application)
    rails = Struct.new(:application, :root).new(application, Rails.root)
    Module.new.tap do |mod|
      mod.const_set(:Rails, rails)
      mod.const_set(:Bullet, Recorder.new)
    end
  end

  def with_env
    previous = @env.keys.index_with { |key| ENV.fetch(key, nil) }
    @env.each { |key, value| ENV[key] = value }
    yield
  ensure
    previous&.each { |key, value| ENV[key] = value }
  end
end
