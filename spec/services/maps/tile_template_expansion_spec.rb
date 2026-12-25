# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Maps::TileTemplateExpansion do
  describe '#addresses' do
    it 'fills the template for an ordinary and a high-density screen' do
      expansion = described_class.new('https://{s}.tiles.example/{z}/{x}/{-y}{r}.png')

      expect(expansion.addresses).to eq(['https://a.tiles.example/1/1/1.png',
                                         'https://a.tiles.example/1/1/1@2x.png'])
    end
  end

  describe '#host' do
    it 'returns the https host the tiles load from' do
      expect(described_class.new('https://tile.openstreetmap.org/{z}/{x}/{y}.png').host)
        .to eq('tile.openstreetmap.org')
    end

    it 'returns nil for a path on this site, credentials, or a blocked port' do
      ['/tiles/{z}/{x}/{y}.png', 'https://user:pw@tiles.example/{z}/{x}/{y}.png',
       'https://tiles.example:25/{z}/{x}/{y}.png'].each do |template|
        expect(described_class.new(template).host).to be_nil, template
      end
    end
  end

  describe '#safe?' do
    it 'accepts an https template that reaches one host on every screen' do
      expect(described_class.new('https://tiles.example/{z}/{x}/{y}{r}.png')).to be_safe
    end

    it 'refuses {r} in the host, which sends high-density screens to another host' do
      expect(described_class.new('https://tiles{r}.example/{z}/{x}/{y}.png')).not_to be_safe
    end

    it 'refuses a template with no host once filled' do
      expect(described_class.new('https://:443/{z}/{x}/{y}.png')).not_to be_safe
    end

    it 'refuses a path on this site' do
      expect(described_class.new('/tiles/{z}/{x}/{y}{r}.png')).not_to be_safe
    end
  end
end
