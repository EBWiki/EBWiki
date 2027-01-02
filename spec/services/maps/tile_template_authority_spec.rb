# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Maps::TileTemplateAuthority do
  describe '.parse' do
    it 'returns nil for a template that is not https' do
      expect(described_class.parse('/tiles/{z}/{x}/{y}.png')).to be_nil
    end

    it 'reads the host and a fixed port' do
      authority = described_class.parse('https://{s}.tiles.example:8443/{z}/{x}/{y}.png')

      expect(authority).to have_attributes(host: '{s}.tiles.example', port: '8443')
    end

    it 'leaves the port nil when none is given' do
      expect(described_class.parse('https://tiles.example/{z}/{x}/{y}.png'))
        .to have_attributes(host: 'tiles.example', port: nil)
    end

    it 'reads a bracketed IPv6 host without mistaking its colons for a port' do
      expect(described_class.parse('https://[2001:db8::1]:8443/{z}/{x}/{y}.png'))
        .to have_attributes(host: '[2001:db8::1]', port: '8443')
    end

    it 'drops a user name before the host' do
      expect(described_class.parse('https://user@tiles.example/{z}/{x}/{y}.png').host).to eq('tiles.example')
    end

    it 'stops at a query string' do
      expect(described_class.parse('https://tiles.example?z={z}&x={x}&y={y}').host).to eq('tiles.example')
    end
  end

  describe '#placeholder_in_port?' do
    it 'is true for a port built from a placeholder' do
      expect(described_class.parse('https://tiles.example:6553{z}/{z}/{x}/{y}.png')).to be_placeholder_in_port
    end

    it 'is false for a fixed port or no port' do
      expect(described_class.parse('https://tiles.example:8443/{z}/{x}/{y}.png')).not_to be_placeholder_in_port
      expect(described_class.parse('https://tiles.example/{z}/{x}/{y}.png')).not_to be_placeholder_in_port
    end
  end

  describe '#non_numeric_port?' do
    it 'is true for an empty port on a domain or bracketed IPv6 host' do
      ['https://tiles.example:/{z}/{x}/{y}.png', 'https://[2001:db8::1]:/{z}/{x}/{y}.png'].each do |template|
        expect(described_class.parse(template)).to be_non_numeric_port, template
      end
    end

    it 'is true for a non-digit port' do
      expect(described_class.parse('https://tiles.example:abc/{z}/{x}/{y}.png')).to be_non_numeric_port
    end

    it 'is false for a fixed numeric port or no port' do
      expect(described_class.parse('https://tiles.example:8443/{z}/{x}/{y}.png')).not_to be_non_numeric_port
      expect(described_class.parse('https://[2001:db8::1]:8443/{z}/{x}/{y}.png')).not_to be_non_numeric_port
      expect(described_class.parse('https://tiles.example/{z}/{x}/{y}.png')).not_to be_non_numeric_port
    end
  end

  describe '#placeholder_in_host?' do
    it 'is true for {s} and each tile number placeholder in the host' do
      %w[{s} {z} {x} {y} {-y}].each do |placeholder|
        expect(described_class.parse("https://t#{placeholder}.tiles.example/{z}/{x}/{y}.png"))
          .to be_placeholder_in_host, placeholder
      end
    end

    it 'is false for placeholders only in the path' do
      expect(described_class.parse('https://tiles.example/{s}/{z}/{x}/{y}.png')).not_to be_placeholder_in_host
    end
  end
end
