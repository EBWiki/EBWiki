# frozen_string_literal: true

require 'rails_helper'

# rubocop:disable Metrics/BlockLength

RSpec.describe 'Maps public case points', type: :request do
  describe 'GET /maps/cases' do
    let!(:mapped_case) { create(:case, title: 'Public Case', city: 'Albany') }
    let!(:unmapped_case) do
      Geocoder::Lookup::Test.add_stub('Unmapped City NY', [])
      create(:case, title: 'Hidden From Map', city: 'Unmapped City')
    end

    it 'returns public map fields only for geocoded cases' do
      get cases_maps_path(format: :json)

      expect(response).to have_http_status(:ok)

      payload = response.parsed_body
      expect(payload).to be_an(Array)
      expect(payload.first.keys.map(&:to_sym)).to match_array(Maps::PublicCasePoints::PUBLIC_FIELDS)
      expect(payload.first).to include(
        'id' => mapped_case.id,
        'name' => 'Public Case',
        'city' => 'Albany'
      )
      expect(payload.first['url']).to eq("/cases/#{mapped_case.slug}")

      ids = payload.pluck('id')
      expect(ids).to include(mapped_case.id)
      expect(ids).not_to include(unmapped_case.id)

      expect(response.body).not_to include('overview')
      expect(response.body).not_to include('summary')
      expect(response.body).not_to include(unmapped_case.title)
    end

    context 'when signed out with a street-geocoded case' do
      let(:exact_lat) { 42.6512345 }
      let(:exact_lng) { -73.7554321 }

      before do
        Geocoder::Lookup::Test.add_stub(
          '742 Synthetic Test Lane Albany NY 12207',
          [{
            'latitude' => exact_lat,
            'longitude' => exact_lng,
            'address' => '742 Synthetic Test Lane Albany NY 12207',
            'city' => 'Albany',
            'state' => 'New York',
            'state_code' => 'NY',
            'country' => 'United States',
            'country_code' => 'US'
          }]
        )
        @street_case = create(
          :case,
          title: 'Synthetic Street Case',
          city: 'Albany',
          address: '742 Synthetic Test Lane',
          zipcode: '12207'
        )
        get cases_maps_path(format: :json)
      end

      it 'does not expose street-level coordinates in the JSON feed' do
        point = response.parsed_body.find { |row| row['id'] == @street_case.id }
        expect(point).to be_present
        expect(point['lat']).to eq(42.7)
        expect(point['lng']).to eq(-73.8)
        expect(point['lat']).not_to eq(exact_lat)
        expect(point['lng']).not_to eq(exact_lng)
      end
    end

    context 'when a signed-in user requests cases' do
      let(:user) { create(:user) }

      before do
        sign_in user
        get cases_maps_path(format: :json)
      end

      it 'returns exact coordinates' do
        mapped_case.reload
        point = response.parsed_body.find { |row| row['id'] == mapped_case.id }
        expect(point['lat']).to eq(mapped_case.latitude.to_f)
        expect(point['lng']).to eq(mapped_case.longitude.to_f)
      end
    end

    context 'when a case changes after the cache is warm' do
      let(:cache) { ActiveSupport::Cache::MemoryStore.new }

      before do
        allow(Rails).to receive(:cache).and_return(cache)
        get cases_maps_path(format: :json)
        mapped_case.update!(title: 'Renamed on the globe')
        get cases_maps_path(format: :json)
      end

      it 'serves the updated title' do
        point = response.parsed_body.find { |row| row['id'] == mapped_case.id }
        expect(point['name']).to eq('Renamed on the globe')
      end
    end

    context 'when coordinates are out of range' do
      before do
        mapped_case.update_columns(latitude: 91.0, longitude: 0.0) # rubocop:disable Rails/SkipsModelValidations
        get cases_maps_path(format: :json)
      end

      it 'omits invalid coordinates like the flat map does' do
        ids = response.parsed_body.pluck('id')
        expect(ids).not_to include(mapped_case.id)
      end
    end
  end
end
# rubocop:enable Metrics/BlockLength
