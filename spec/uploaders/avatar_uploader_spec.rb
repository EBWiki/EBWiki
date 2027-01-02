# frozen_string_literal: true

require 'rails_helper'

# rubocop:disable Metrics/BlockLength
RSpec.describe AvatarUploader do
  let(:case_record) { create(:case) }
  let(:uploader) { described_class.new(case_record, :avatar) }
  let(:fixture_path) { Rails.root.join('spec/fixtures/files/case_avatar.png') }
  let(:spec_root) { Rails.root.join('tmp/carrierwave-spec') }

  around do |example|
    saved = {
      storage: CarrierWave::Uploader::Base.storage,
      enable_processing: CarrierWave::Uploader::Base.enable_processing,
      root: CarrierWave::Uploader::Base.root
    }
    CarrierWave::Uploader::Base.storage = :file
    CarrierWave::Uploader::Base.enable_processing = true
    CarrierWave::Uploader::Base.root = spec_root
    FileUtils.mkdir_p(spec_root)

    example.run
  ensure
    CarrierWave::Uploader::Base.storage = saved[:storage]
    CarrierWave::Uploader::Base.enable_processing = saved[:enable_processing]
    CarrierWave::Uploader::Base.root = saved[:root]
    FileUtils.rm_rf(spec_root)
  end

  it 'creates all four image versions at the expected dimensions' do
    uploader.store!(File.open(fixture_path))

    {
      large_avatar: [250, 250],
      medium_avatar: [150, 150],
      small_avatar: [35, 35],
      thumb: [50, 50]
    }.each do |name, (width, height)|
      version = uploader.send(name)
      path = version.file.path
      expect(path).to be_present

      image = Vips::Image.new_from_file(path)
      expect(image.width).to eq(width)
      expect(image.height).to eq(height)
    end
  end

  it 'strips PNG text metadata from versions' do
    png_with_text = Tempfile.new(['gps-comment', '.png'])
    png_with_text.binmode
    png_with_text.write(Vips::Image.black(40, 40).write_to_buffer('.png', strip: false))
    png_with_text.flush
    image = Vips::Image.new_from_file(png_with_text.path)
    image = image.mutate { |m| m.set!('png-comment-EXIF', 'gps data') }
    image.write_to_file(png_with_text.path)

    uploader.store!(File.open(png_with_text.path))
    stored = Vips::Image.new_from_file(uploader.large_avatar.file.path)
    expect(stored.get_fields.grep(/\Apng-/)).to be_empty
  ensure
    png_with_text&.close!
  end

  it 'rejects disallowed extensions' do
    webp = Tempfile.new(['portrait', '.webp'])
    webp.write('not-a-real-webp')
    webp.flush
    expect { uploader.store!(webp) }.to raise_error(CarrierWave::IntegrityError)
  ensure
    webp&.close!
  end

  it 'keeps multiple frames for animated GIF versions' do
    unless system('which convert > /dev/null 2>&1')
      skip 'ImageMagick convert is required to build the animated GIF fixture'
    end

    animated = Rails.root.join('spec/fixtures/files/case_avatar_animated.gif')
    unless animated.exist?
      system(
        'convert', '-size', '20x20', 'xc:red',
        '(', '-size', '20x20', 'xc:blue', '-delay', '20', ')',
        '-loop', '0', animated.to_s,
        exception: true
      )
    end

    uploader.store!(File.open(animated))
    pages = Vips::Image.new_from_file(uploader.large_avatar.file.path).get('n-pages')
    expect(pages.to_i).to be > 1
  end

  it 'allows only image extensions' do
    expect(uploader.extension_allowlist).to match_array(%w[jpg jpeg gif png])
  end
end
# rubocop:enable Metrics/BlockLength
