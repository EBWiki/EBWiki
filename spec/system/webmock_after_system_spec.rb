# frozen_string_literal: true

require 'rails_helper'
require 'net/http'

RSpec.describe 'WebMock after system examples', order: :defined do
  it 'runs a system example so Capybara hooks execute', type: :system do
    visit root_path
    expect(page).to have_current_path(root_path, ignore_query: true)
  end

  it 'blocks non-localhost HTTP after system teardown', type: :request do
    expect do
      Net::HTTP.get(URI('https://example.com/'))
    end.to raise_error(WebMock::NetConnectNotAllowedError)

    expect do
      Net::HTTP.get(URI('http://127.0.0.1:9/'))
    end.to raise_error(WebMock::NetConnectNotAllowedError)
  end
end
