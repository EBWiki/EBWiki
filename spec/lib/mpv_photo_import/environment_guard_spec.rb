# frozen_string_literal: true

require 'rails_helper'

RSpec.describe MpvPhotoImport::EnvironmentGuard do
  include RailsEnvHelper

  describe '.allowed?' do
    it 'allows staging' do
      stub_rails_env('staging')

      expect(described_class.allowed?).to be(true)
    end

    %w[production development test review staging_copy STAGING].each do |environment|
      it "refuses #{environment}" do
        stub_rails_env(environment)

        expect(described_class.allowed?).to be(false)
      end
    end

    it 'refuses the test environment the suite runs in' do
      expect(described_class.allowed?).to be(false)
    end

    it 'takes no environment from the caller' do
      expect { described_class.allowed?('staging') }.to raise_error(ArgumentError)
    end
  end

  describe '.ensure_allowed!' do
    it 'returns nil in staging' do
      stub_rails_env('staging')

      expect(described_class.ensure_allowed!).to be_nil
    end

    it 'raises with the current environment in the message elsewhere' do
      stub_rails_env('development')

      expect { described_class.ensure_allowed! }
        .to raise_error(described_class::EnvironmentNotAllowedError,
                        'MPV photo import runs on staging only (current environment: development)')
    end
  end
end
