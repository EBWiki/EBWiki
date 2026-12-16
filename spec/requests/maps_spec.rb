# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Maps', type: :request do
  def embedded_pins(body)
    json = body[%r{<script type="application/json" data-case-map-pins>(.*?)</script>}m, 1]
    JSON.parse(json)
  end

  describe 'GET /maps' do
    let!(:first_case) { create(:case, title: 'First mapped case', city: 'Albany') }
    let!(:second_case) { create(:case, title: 'Second mapped case', city: 'Albany') }

    before do
      create(:case, title: 'Case without a location').update_columns(latitude: nil, longitude: nil)
    end

    it 'returns 200' do
      get '/maps'

      expect(response).to have_http_status(:ok)
    end

    it 'embeds exactly the cases that have a location' do
      get '/maps'

      pins = embedded_pins(response.body)
      expect(pins.pluck('title')).to contain_exactly('First mapped case', 'Second mapped case')
      expect(pins.pluck('url'))
        .to contain_exactly("/cases/#{first_case.slug}", "/cases/#{second_case.slug}")
      expect(pins.first.keys).to contain_exactly('lat', 'lng', 'title', 'city', 'url')
    end

    it 'loads the case map scripts and styles' do
      get '/maps'

      expect(response.body).to match(%r{<script src="/assets/case_map[^"]*\.js"[^>]*defer})
      expect(response.body).to match(%r{<link[^>]*href="/assets/case_map[^"]*\.css"})
    end

    it 'points the map at the OpenStreetMap tile server with its credit' do
      get '/maps'

      expect(response.body).to include('data-tile-url="https://tile.openstreetmap.org/{z}/{x}/{y}.png"')
      expect(response.body).to include('https://www.openstreetmap.org/copyright')
    end

    it 'no longer shows the outcome legend, which the pins cannot match' do
      get '/maps'

      expect(response.body).not_to include('ebwiki-map-legend')
    end

    it 'escapes a case title that tries to close the script tag' do
      create(:case, title: '</script><script>alert(1)</script>')

      get '/maps'

      expect(response.body).not_to include('</script><script>alert(1)')
      expect(embedded_pins(response.body).pluck('title'))
        .to include('</script><script>alert(1)</script>')
    end
  end

  describe 'GET /maps/:id' do
    it 'shows the full map instead of an error' do
      create(:case, title: 'Mapped case')

      get '/maps/anything'

      expect(response).to have_http_status(:ok)
      expect(embedded_pins(response.body).pluck('title')).to eq(['Mapped case'])
    end
  end

  describe 'case pages' do
    it 'shows a location map for a case with coordinates' do
      this_case = create(:case, title: 'Located case')

      get "/cases/#{this_case.slug}"

      expect(response.body).to include('data-case-location-map')
      expect(response.body).to match(%r{<script src="/assets/case_map[^"]*\.js"})
    end

    it 'still shows the case, with OpenStreetMap tiles, when the tile setting is unusable' do
      this_case = create(:case, title: 'Located case')
      allow(ENV).to receive(:[]).and_call_original
      allow(ENV).to receive(:[]).with('CASE_MAP_TILE_URL').and_return('/\\tiles.example/{z}/{x}/{y}.png')

      get "/cases/#{this_case.slug}"

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Located case', Maps::TileLayerSettings::DEFAULT_URL)
    end

    it 'shows no map for a case without coordinates' do
      this_case = create(:case, title: 'Unlocated case')
      this_case.update_columns(latitude: nil, longitude: nil)

      get "/cases/#{this_case.slug}"

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('data-case-location-map')
      expect(response.body).not_to include('/assets/case_map')
    end
  end

  describe 'other pages' do
    it 'do not load the case map assets' do
      get '/'

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('/assets/case_map')
    end
  end
end
