# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AvatarVipsProcessing do
  describe '.animated_gif?' do
    it 'returns false for a PNG' do
      path = Rails.root.join('spec/fixtures/files/case_avatar.png')
      expect(described_class.animated_gif?(path)).to be(false)
    end
  end

  describe '.strip_png_text_fields' do
    it 'removes png-* metadata fields' do
      path = Rails.root.join('spec/fixtures/files/png_with_text_comment.png')
      image = Vips::Image.new_from_file(path.to_s)
      expect(image.get_fields.grep(/\Apng-/)).not_to be_empty

      stripped = described_class.strip_png_text_fields(image)
      expect(stripped.get_fields.grep(/\Apng-/)).to be_empty
    end
  end
end
