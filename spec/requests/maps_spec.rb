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

  # The pins are cached for hours. An edit that moves or removes a case must
  # reach the next map request, not wait for the cache to run out.
  describe 'cached pins after a case changes' do
    let(:cache) { ActiveSupport::Cache::MemoryStore.new }
    let!(:moved_case) { create(:case, title: 'Moved case') }
    let!(:removed_case) { create(:case, title: 'Removed case') }

    before do
      allow(Rails).to receive(:cache).and_return(cache)
      get '/maps'
    end

    def pin_titled(title)
      embedded_pins(response.body).find { |pin| pin['title'] == title }
    end

    it 'warms the cache on the first request' do
      expect(cache.exist?(Maps::CasePinSource.new.cache_key)).to be(true)
      expect(pin_titled('Moved case')).to be_present
    end

    it 'shows the new position after a case is moved' do
      moved_case.update!(latitude: 40.7128, longitude: -74.006, summary: 'Moved')

      get '/maps'

      expect(pin_titled('Moved case')).to include('lat' => 40.7128, 'lng' => -74.006)
    end

    it 'drops the pin after a case loses its coordinates' do
      moved_case.update!(latitude: nil, longitude: nil, summary: 'No location')

      get '/maps'

      expect(pin_titled('Moved case')).to be_nil
      expect(pin_titled('Removed case')).to be_present
    end

    it 'drops the pin after a case is removed' do
      removed_case.destroy!

      get '/maps'

      expect(pin_titled('Removed case')).to be_nil
      expect(pin_titled('Moved case')).to be_present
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
    it 'shows a one-pin location map for a case with coordinates' do
      this_case = create(:case, title: 'Located case')

      get "/cases/#{this_case.slug}"

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('data-case-location-map')
      expect(response.body).to match(%r{<script src="/assets/case_map[^"]*\.js"})
      expect(response.body).to include('Map showing where Located case took place')
    end

    it 'embeds only this case as the pin, with a local link to its page' do
      this_case = create(:case, title: 'Located case')
      create(:case, title: 'Another case')

      get "/cases/#{this_case.slug}"

      pin = JSON.parse(Nokogiri::HTML(response.body).at_css('#case-location-map')['data-case-pin'])
      expect(pin).to include('title' => 'Located case', 'url' => "/cases/#{this_case.slug}")
    end

    it 'shows no map and loads no map assets when the case has no location' do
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
