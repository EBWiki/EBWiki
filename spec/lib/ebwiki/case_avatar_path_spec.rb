# frozen_string_literal: true

require 'rails_helper'

RSpec.describe EBWiki::CaseAvatarPath do
  describe '.corrected_filename' do
    it 'returns a basename unchanged' do
      expect(described_class.corrected_filename('portrait.jpg')).to eq('portrait.jpg')
    end

    it 'strips duplicated store path segments like cases 4385 and 4386' do
      raw = 'uploads/case/avatar/4385/uploads/case/avatar/4385/face.jpg'
      expect(described_class.corrected_filename(raw)).to eq('face.jpg')
      expect(described_class.malformed?(raw)).to be(true)
    end

    it 'terminates on repeatedly doubled path segments' do
      raw = 'uploads/case/avatar/1/uploads/case/avatar/1/uploads/case/avatar/1/face.jpg'
      expect { described_class.corrected_filename(raw) }.not_to raise_error
      expect(described_class.corrected_filename(raw)).to eq('face.jpg')
    end
  end

  describe '.object_key' do
    it 'builds CarrierWave keys for each version prefix' do
      expect(described_class.object_key(1, 'a.jpg')).to eq('uploads/case/avatar/1/a.jpg')
      expect(described_class.object_key(1, 'a.jpg', version_prefix: 'large_avatar_'))
        .to eq('uploads/case/avatar/1/large_avatar_a.jpg')
    end
  end
end