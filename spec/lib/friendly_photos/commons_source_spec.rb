# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FriendlyPhotos::CommonsSource do
  let(:commons) { 'https://upload.wikimedia.org/wikipedia/commons' }
  let(:original) { "#{commons}/3/3c/Jane_Doe_at_the_library.jpg" }
  let(:preview) { "#{commons}/thumb/3/3c/Jane_Doe_at_the_library.jpg/640px-Jane_Doe_at_the_library.jpg" }
  let(:calls) { [] }

  def fixture(name)
    JSON.parse(Rails.root.join('spec/fixtures/friendly_photos', name).read)
  end

  def search_with(body)
    recorded = calls
    http = Object.new
    http.define_singleton_method(:get_json) do |url, params|
      recorded << { url: url, params: params }
      body
    end
    described_class.new(http: http).call(query: 'Jane Doe Albany')
  end

  it 'asks Wikimedia for a preview no wider than the card needs' do
    search_with(fixture('commons_search_with_preview.json'))

    expect(calls.first[:params]).to include(iiurlwidth: '640')
    expect(calls.first[:params][:iiprop]).to include('url')
  end

  it 'keeps the original as the photo address and the thumbnail as the preview' do
    hit = search_with(fixture('commons_search_with_preview.json')).first

    expect(hit.image_url).to eq(original)
    expect(hit.preview_url).to eq(preview)
  end

  it 'leaves the preview empty when Wikimedia sends no thumbnail' do
    hit = search_with(fixture('commons_search_public_domain.json')).first

    expect(hit.image_url).to eq("#{commons}/b/bc/Jane_Doe_archive.jpg")
    expect(hit.preview_url).to be_nil
  end
end
