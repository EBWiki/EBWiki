# frozen_string_literal: true

# Playwright boots Rails through e2e/rails.rb. Map tile stubs and routes must
# never activate in production or staging, even when EBWIKI_E2E is set.
module EbwikiE2e
  PLAYWRIGHT_RAILS_ENVS = %w[development test].freeze
  FORBIDDEN_RAILS_ENVS = %w[production staging].freeze

  def self.playwright_rails_env?(env_name = rails_env_name)
    PLAYWRIGHT_RAILS_ENVS.include?(env_name)
  end

  def self.maps_stub_enabled?
    ENV['EBWIKI_E2E'] == '1' && playwright_rails_env?
  end

  def self.rails_env_name(argv: ARGV)
    ENV['RAILS_ENV'] || ENV['RACK_ENV'] || rails_env_from_argv(argv) || 'development'
  end

  def self.rails_env_from_argv(argv)
    args = argv.dup
    while (arg = args.shift)
      if %w[-e --environment].include?(arg)
        value = args.shift
        return value if value
      elsif arg.start_with?('--environment=')
        return arg.split('=', 2).last
      end
    end
    nil
  end
end
