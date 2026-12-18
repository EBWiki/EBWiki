# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Maps::BrowserPorts do
  describe '.usable?' do
    it 'accepts the usual https port and other open ports' do
      expect([443, 8443, 3000].map { |port| described_class.usable?(port) }).to all(be(true))
    end

    it 'refuses ports browsers block for other protocols' do
      expect([25, 6000, 6679, 4190, 10_080].map { |port| described_class.usable?(port) }).to all(be(false))
    end

    it 'refuses ports outside the valid range and a missing port' do
      expect([0, 65_536, -1, nil].map { |port| described_class.usable?(port) }).to all(be(false))
    end
  end
end
