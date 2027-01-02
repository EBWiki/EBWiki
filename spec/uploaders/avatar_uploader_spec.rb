# frozen_string_literal: true

require 'rails_helper'

# rubocop:disable-next Metrics/BlockLength
RSpec.describe AvatarUploader do
  let(:case_record) { create(:case) }
  let(:uploader) { described_class.new(case_record, :avatar) }
  let(:fixture_path) { Rails.root.join('spec/fixtures/files/case_avatar.png') }
  let(:spec_root) { Rails.root.join('tmp/carrierwave-spec') }

  around do |example|
    saved = {
      storage: CarrierWave::Uploader::Base.storage,
      base_processing: CarrierWave::Uploader::Base.enable_processing,
      avatar_processing: AvatarUploader.enable_processing,
      root: CarrierWave::Uploader::Base.root
    }
    CarrierWave::Uploader::Base.storage = :file
    CarrierWave::Uploader::Base.enable_processing = true
    AvatarUploader.enable_processing = true
    CarrierWave::Uploader::Base.root = spec_root
    FileUtils.mkdir_p(spec_root)

    example.run
  ensure
    CarrierWave::Uploader::Base.storage = saved[:storage]
    CarrierWave::Uploader::Base.enable_processing = saved[:base_processing]
    AvatarUploader.enable_processing = saved[:avatar_processing]
    CarrierWave::Uploader::Base.root = saved[:root]
    uploader_setting_ivars = %i[@root @storage @enable_processing]
    ObjectSpace.each_object(Class).select { |klass| klass <= AvatarUploader }.each do |klass|
      uploader_setting_ivars.each do |name|
        klass.remove_instance_variable(name) if klass.instance_variable_defined?(name)
      end
    end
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
    png_with_text = Rails.root.join('spec/fixtures/files/png_with_text_comment.png')
    expect(Vips::Image.new_from_file(png_with_text.to_s).get_fields.grep(/\Apng-/)).not_to be_empty

    uploader.store!(File.open(png_with_text))
    stored = Vips::Image.new_from_file(uploader.large_avatar.file.path)
    expect(stored.get_fields.grep(/\Apng-/)).to be_empty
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
