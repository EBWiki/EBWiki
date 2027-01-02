# frozen_string_literal: true

require 'rails_helper'

RSpec.describe EBWiki::CaseAvatarVersionRegenerator do
  describe '#create_missing_versions' do
    it 'raises RegenerationError when bytes are not a valid image' do
      target = double('fog_target')
      allow(target).to receive(:upload_object)
      missing = [EBWiki::CaseAvatarPath.object_key(1, 'face.jpg', version_prefix: 'thumb_')]

      expect do
        described_class.new.create_missing_versions(1, 'face.jpg', 'not-an-image', missing, target)
      end.to raise_error(EBWiki::CaseAvatarBackfill::RegenerationError)
    end
  end
end