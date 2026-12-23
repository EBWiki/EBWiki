# frozen_string_literal: true

require 'rails_helper'
require_relative '../../../lib/friendly_photos/image_fetcher'

RSpec.describe FriendlyPhotos::ImageFetcher do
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

  it 'keeps photos larger than a web page may be' do
    body = "\xFF\xD8\xFF".b + ('a' * 3_000_000)
    stub_request(:get, url).to_return(status: 200, body: body, headers: { 'Content-Type' => 'image/jpeg' })

    image = fetcher.get(url)

    expect([image.body.bytesize, image.cut_short]).to eq([body.bytesize, false])
  end

  it 'marks a photo cut short at the size limit, keeping its start' do
    stub_const("#{described_class}::MAX_IMAGE_BYTES", 10)
    stub_request(:get, url).to_return(status: 200, body: "\xFF\xD8\xFF".b + ('a' * 50),
                                      headers: { 'Content-Type' => 'image/jpeg' })

    image = fetcher.get(url)

    expect([image.body.bytesize, image.cut_short]).to eq([10, true])
  end

  it 'refuses a page that is not an image, saying what came instead' do
    stub_request(:get, url).to_return(status: 200, body: '<html>',
                                      headers: { 'Content-Type' => 'text/html; charset=utf-8' })

    expect { fetcher.get(url) }.to raise_error(FriendlyPhotos::RequestError, 'not_image:text/html')
  end

  it 'reads the file type from the first bytes when the server names none' do
    { "\x89PNG\r\n".b => 'png', "\xFF\xD8\xFF\xE0".b => 'jpg', 'RIFF1234WEBPVP8'.b => 'webp' }.each do |body, ext|
      stub_request(:get, url).to_return(status: 200, body: body)

      expect(fetcher.get(url).extension).to eq(ext)
    end
  end

  it 'refuses an untyped body that is not an image' do
    stub_request(:get, url).to_return(status: 200, body: '<html>')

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
