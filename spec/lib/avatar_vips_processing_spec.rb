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
      image = Vips::Image.black(10, 10).mutate { |m| m.set!('png-comment-test', 'value') }
      stripped = described_class.strip_png_text_fields(image)
      expect(stripped.get_fields.grep(/\Apng-/)).to be_empty
    end
  end
end
