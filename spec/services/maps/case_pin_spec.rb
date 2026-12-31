# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Maps::CasePin do
  let(:url_helpers) { Rails.application.routes.url_helpers }

  describe '.for_case' do
    it 'builds a pin from a case with coordinates' do
      this_case = create(:case, title: 'Jane Doe', city: 'Albany')

      pin = described_class.for_case(this_case, url_helpers:)

      expect(pin).to have_attributes(
        latitude: this_case.latitude.to_f,
        longitude: this_case.longitude.to_f,
        title: 'Jane Doe',
        city: 'Albany',
        url: "/cases/#{this_case.slug}"
      )
    end

    it 'returns nil when the case has no coordinates' do
      this_case = create(:case)
      this_case.update_columns(latitude: nil, longitude: nil)

      expect(described_class.for_case(this_case, url_helpers:)).to be_nil
    end

    it 'returns nil when the coordinates are out of range' do
      record = instance_double(Case, latitude: 120.0, longitude: 10.0)

      expect(described_class.for_case(record, url_helpers:)).to be_nil
    end
  end

  describe '.mappable?' do
    it 'accepts numbers and numeric strings inside the valid range' do
      expect(described_class.mappable?(42.65, -73.75)).to be(true)
      expect(described_class.mappable?('-90', '180')).to be(true)
    end

    it 'rejects missing, non-numeric and out-of-range values' do
      expect(described_class.mappable?(nil, 1)).to be(false)
      expect(described_class.mappable?('north', 1)).to be(false)
      expect(described_class.mappable?(90.1, 0)).to be(false)
      expect(described_class.mappable?(0, -180.1)).to be(false)
    end
  end

  describe '.new' do
    it 'refuses coordinates out of range' do
      expect do
        described_class.new(latitude: 91, longitude: 0, title: 't', city: 'c', url: '/cases/t')
      end.to raise_error(ArgumentError, /out of range/)
    end
  end

  describe '#to_h' do
    it 'uses the short keys the browser code reads' do
      pin = described_class.new(latitude: 1.5, longitude: 2.5, title: 'T', city: 'C', url: '/cases/t')

      expect(pin.to_h).to eq(lat: 1.5, lng: 2.5, title: 'T', city: 'C', url: '/cases/t')
    end
  end
end
