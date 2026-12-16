# frozen_string_literal: true

require 'rails_helper'

RSpec.describe MpvPhotoImport::EnvironmentGuard do
  describe '.allowed?' do
    it 'allows staging' do
      expect(described_class.allowed?('staging')).to be(true)
    end

    it 'accepts an ActiveSupport::EnvironmentInquirer' do
      expect(described_class.allowed?(ActiveSupport::EnvironmentInquirer.new('staging'))).to be(true)
    end

    %w[production development test review staging_copy STAGING].each do |environment|
      it "refuses #{environment}" do
        expect(described_class.allowed?(environment)).to be(false)
      end
    end

    it 'refuses a blank environment' do
      expect(described_class.allowed?('')).to be(false)
      expect(described_class.allowed?(nil)).to be(false)
    end

    it 'reads Rails.env by default' do
      expect(described_class.allowed?).to be(false)

      allow(Rails).to receive(:env).and_return(ActiveSupport::EnvironmentInquirer.new('staging'))
      expect(described_class.allowed?).to be(true)
    end
  end

  describe '.ensure_allowed!' do
    it 'returns nil in staging' do
      expect(described_class.ensure_allowed!('staging')).to be_nil
    end

    it 'raises with the current environment in the message elsewhere' do
      expect { described_class.ensure_allowed!('development') }
        .to raise_error(described_class::EnvironmentNotAllowedError,
                        'MPV photo import runs on staging only (current environment: development)')
    end
  end
end
