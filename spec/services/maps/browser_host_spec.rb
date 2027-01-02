# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Maps::BrowserHost do
  describe '.valid?' do
    it 'accepts ordinary host names, including ones whose last label only looks like hex' do
      %w[tile.openstreetmap.org a.tiles.example 256.tiles.example tiles.example. tiles.0x1g].each do |host|
        expect(described_class.valid?(host)).to be(true), host
      end
    end

    it 'accepts valid IPv4 addresses in the forms browsers allow' do
      %w[192.168.1.1 127.1 0x7f.0.0.1 0300.0250.1.1 3232235777 1.2.3.0x].each do |host|
        expect(described_class.valid?(host)).to be(true), host
      end
    end

    it 'refuses hosts that end in a number but are not valid IPv4 addresses' do
      %w[192.168.1.256 tiles.256 1.2.3.4.5 08.1.1.1 tiles.0x10 4294967296].each do |host|
        expect(described_class.valid?(host)).to be(false), host
      end
    end

    it 'refuses percent signs, which browsers decode before checking the host' do
      %w[tiles.%32%35%36 tile%2Eexample %74iles.example].each do |host|
        expect(described_class.valid?(host)).to be(false), host
      end
    end

    it 'refuses Punycode labels and characters a plain domain does not use' do
      %w[xn--zz.example tiles.XN--abc tiles!.example tiles..example .].each do |host|
        expect(described_class.valid?(host)).to be(false), host
      end
    end

    it 'accepts bracketed IPv6 addresses' do
      ['[2001:db8::1]', '[::1]', '[::ffff:192.168.1.1]'].each do |host|
        expect(described_class.valid?(host)).to be(true), host
      end
    end

    it 'refuses bracketed hosts that are not plain IPv6 addresses' do
      ['[v1.example]', '[192.168.1.1]', '[2001:db8::1%25eth0]', '[2001:db8::1/64]', '[2001:db8::g]', '[::1'].each do |host|
        expect(described_class.valid?(host)).to be(false), host
      end
    end
  end

  describe '.ipv4_address' do
    it 'reads the shortened forms the URL standard allows' do
      expect(described_class.ipv4_address('127.1')).to eq((127 * (256**3)) + 1)
      expect(described_class.ipv4_address('0x7f.0.0.1')).to eq((127 * (256**3)) + 1)
    end
  end
end
