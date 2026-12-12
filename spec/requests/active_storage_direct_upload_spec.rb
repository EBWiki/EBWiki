# frozen_string_literal: true

require 'rails_helper'

# Request-level check that an anonymous client cannot create Active Storage
# blobs. See spec/routing/active_storage_routes_spec.rb for why the routes are off.
RSpec.describe 'Active Storage direct upload', type: :request do
  let(:blob_params) do
    {
      blob: {
        filename: 'photo.jpg',
        byte_size: 1024,
        checksum: 'qbJ1ko6m+j3ZXyY0m7bv9g==',
        content_type: 'image/jpeg'
      }
    }
  end

  it 'rejects an anonymous direct upload and creates no blob' do
    expect do
      expect do
        post '/rails/active_storage/direct_uploads', params: blob_params, as: :json
      end.to raise_error(ActionController::RoutingError)
    end.not_to change(ActiveStorage::Blob, :count)
  end

  it 'rejects a direct upload from a signed-in user' do
    sign_in create(:user)

    expect do
      post '/rails/active_storage/direct_uploads', params: blob_params, as: :json
    end.to raise_error(ActionController::RoutingError)
  end
end
