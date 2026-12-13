# frozen_string_literal: true

require 'rails_helper'
require_relative 'proof_helpers'

RSpec.describe FriendlyPhotos::Proof::ImageFetcher do
  subject(:fetcher) { described_class.new(user_agent: 'EBWiki photo finder', retries: 0) }

  let(:url) { 'https://news.example.com/jane.jpg' }

  it 'returns the image bytes with an extension from the content type' do
    stub = stub_request(:get, url).with(headers: { 'Accept' => /image\/jpeg/ })
                                  .to_return(status: 200, body: "\xFF\xD8\xFF".b,
                                             headers: { 'Content-Type' => 'image/jpeg' })

    image = fetcher.get(url)

    expect([image.body, image.extension]).to eq(["\xFF\xD8\xFF".b, 'jpg'])
    expect(stub).to have_been_requested
  end

  it 'refuses a page that is not an image, saying what came instead' do
    stub_request(:get, url).to_return(status: 200, body: '<html>',
                                      headers: { 'Content-Type' => 'text/html; charset=utf-8' })

    expect { fetcher.get(url) }.to raise_error(FriendlyPhotos::RequestError, 'not_image:text/html')
  end

  it 'refuses a body with no content type' do
    stub_request(:get, url).to_return(status: 200, body: 'x')

    expect { fetcher.get(url) }.to raise_error(FriendlyPhotos::RequestError, 'not_image')
  end

  it 'reports an HTTP error code' do
    stub_request(:get, url).to_return(status: 403)

    expect { fetcher.get(url) }.to raise_error(FriendlyPhotos::RequestError, 'http_403')
  end

  it 'refuses private addresses' do
    expect { fetcher.get('http://127.0.0.1/a.png') }.to raise_error(FriendlyPhotos::RequestError, 'blocked_address')
  end
end
