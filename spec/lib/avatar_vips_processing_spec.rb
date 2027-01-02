# frozen_string_literal: true

require 'rails_helper'

# rubocop:disable-next Metrics/BlockLength
RSpec.describe AvatarVipsProcessing do
  describe '.image_gif?' do
    it 'returns false for a PNG' do
      path = Rails.root.join('spec/fixtures/files/case_avatar.png')
      expect(described_class.image_gif?(path)).to be(false)
    end

    it 'returns false when a TIFF is renamed with a .gif extension' do
      tiff = Rails.root.join('spec/fixtures/files/multipage.tiff')
      skip 'ImageMagick convert is required to build the multipage TIFF fixture' unless tiff.exist?

      Dir.mktmpdir do |tmpdir|
        fake_gif = Pathname.new(tmpdir).join('not-really.gif')
        FileUtils.cp(tiff, fake_gif)
        expect(described_class.image_gif?(fake_gif)).to be(false)
        expect(described_class.animated_gif?(fake_gif)).to be(false)
      end
    end
  end

  describe '.animated_gif?' do
    it 'returns false for a PNG' do
      path = Rails.root.join('spec/fixtures/files/case_avatar.png')
      expect(described_class.animated_gif?(path)).to be(false)
    end

    it 'returns false for a single-frame GIF' do
      unless system('which convert > /dev/null 2>&1')
        skip 'ImageMagick convert is required to build the static GIF fixture'
      end

      static_gif = Rails.root.join('spec/fixtures/files/case_avatar_static.gif')
      unless static_gif.exist?
        system('convert', '-size', '20x20', 'xc:green', static_gif.to_s, exception: true)
      end

      expect(described_class.image_gif?(static_gif)).to be(true)
      expect(described_class.animated_gif?(static_gif)).to be(false)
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
