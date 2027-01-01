# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Profile page', type: :request do
  let(:owner) { create(:user, last_sign_in_at: Time.zone.local(2026, 12, 1, 9, 0)) }

  it 'offers a message to a signed-in reader only' do
    get "/users/#{owner.slug}"
    expect(response.body).not_to include('Send a Message')

    sign_in(create(:user))
    get "/users/#{owner.slug}"
    expect(response.body).to include('Send a Message')
  end

  it 'says so when there is no bio' do
    owner.update_columns(description: '')
    get "/users/#{owner.slug}"
    expect(response.body).to include('No bio yet.')

    owner.update_columns(description: 'A made-up bio.')
    get "/users/#{owner.slug}"
    expect(response.body).to include('A made-up bio.')
    expect(response.body).not_to include('No bio yet.')
  end
end
