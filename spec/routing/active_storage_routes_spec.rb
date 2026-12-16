# frozen_string_literal: true

require 'rails_helper'

# EBWiki uses Active Storage only for the case photo backfill (#4681). Nothing
# in the app uploads or serves Active Storage files yet, so its built-in routes
# stay off. Otherwise anyone, signed in or not, could create blobs through the
# direct-upload endpoint once the Active Storage tables exist.
# Turn the routes back on deliberately, with access checks, in the change that
# first displays or accepts photos.
RSpec.describe 'Active Storage routes', type: :routing do
  it 'does not route the direct-upload endpoint' do
    expect(post: '/rails/active_storage/direct_uploads').not_to be_routable
  end

  it 'does not route blob downloads or redirects' do
    expect(get: '/rails/active_storage/blobs/redirect/signed-id/photo.jpg').not_to be_routable
    expect(get: '/rails/active_storage/blobs/proxy/signed-id/photo.jpg').not_to be_routable
  end

  it 'does not route disk-service uploads' do
    expect(put: '/rails/active_storage/disk/encoded-token').not_to be_routable
  end

  it 'defines no direct-upload URL helper' do
    expect(Rails.application.routes.url_helpers).not_to respond_to(:rails_direct_uploads_path)
  end
end
