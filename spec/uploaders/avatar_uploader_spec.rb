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

  it 'converts wide-gamut JPEG pixels to sRGB before stripping the profile' do
    path = Rails.root.join('spec/fixtures/files/wide_gamut_adobe_rgb.jpg')
    skip 'wide_gamut_adobe_rgb.jpg fixture is required' unless path.exist?

    source = Vips::Image.new_from_file(path.to_s)
    raw_centre = source.getpoint(source.width / 2, source.height / 2)

    resized_path = ImageProcessing::Vips.source(path).resize_to_fill(250, 250).call
    reference = AvatarVipsProcessing.convert_to_srgb(Vips::Image.new_from_file(resized_path.path))
    reference_centre = reference.getpoint(reference.width / 2, reference.height / 2)

    uploader.store!(File.open(path))
    stored = Vips::Image.new_from_file(uploader.large_avatar.file.path)
    stored_centre = stored.getpoint(stored.width / 2, stored.height / 2)

    expect(stored.get_typeof('icc-profile-data')).to eq(0)
    expect(stored_centre.map(&:round)).not_to eq(raw_centre.map(&:round))
    stored_centre.zip(reference_centre).each do |actual, expected|
      expect((actual - expected).abs).to be <= 2.0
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

  def centre_pixels_for_each_frame(path)
    page_count = Vips::Image.new_from_file(path.to_s).get('n-pages').to_i
    (0...page_count).map do |page|
      image = Vips::Image.new_from_file(path.to_s, page: page)
      image.getpoint(image.width / 2, image.height / 2)
    end
  end

  def yellow_channel?(sample)
    channels = Array(sample).map(&:to_i)
    return false if channels.size < 3

    channels[0] > 200 && channels[1] > 200 && channels[2] < 80
  end

  it 'routes a TIFF renamed as .gif through libvips, not the animated GIF pipeline' do
    tiff = Rails.root.join('spec/fixtures/files/multipage.tiff')
    skip 'Committed multipage.tiff fixture is required' unless tiff.exist?

    Dir.mktmpdir do |tmpdir|
      fake_gif = Pathname.new(tmpdir).join('pages.tiff.gif')
      FileUtils.cp(tiff, fake_gif)
      expect(AvatarVipsProcessing.animated_gif?(fake_gif)).to be(false)

      uploader.store!(File.open(fake_gif))
      stored = uploader.large_avatar.file.path
      expect(stored).to be_present
      image = Vips::Image.new_from_file(stored)
      expect(image.width).to eq(250)
      expect(image.height).to eq(250)
    end
  end

  it 'centre-crops every frame of a wide animated GIF' do
    unless system('which convert > /dev/null 2>&1')
      skip 'ImageMagick convert is required to build the animated GIF fixture'
    end

    wide_gif = Rails.root.join('spec/fixtures/files/wide_animated_center.gif')
    unless wide_gif.exist?
      frame_one = Rails.root.join('tmp/wide_gif_frame1.png')
      frame_two = Rails.root.join('tmp/wide_gif_frame2.png')
      FileUtils.mkdir_p(Rails.root.join('tmp'))
      system(
        'convert', '-size', '100x40', 'xc:navy', '-fill', 'yellow', '-draw', 'rectangle 40,0 60,40',
        frame_one.to_s,
        exception: true
      )
      system(
        'convert', '-size', '100x40', 'xc:maroon',
        '-fill', 'yellow', '-draw', 'rectangle 40,0 60,40',
        frame_two.to_s,
        exception: true
      )
      system('convert', '-delay', '20', '-loop', '0', frame_one.to_s, frame_two.to_s, wide_gif.to_s,
             exception: true)
    end

    uploader.store!(File.open(wide_gif))
    path = uploader.large_avatar.file.path
    pages = Vips::Image.new_from_file(path).get('n-pages').to_i
    expect(pages).to be > 1

    centre_pixels_for_each_frame(path).each_with_index do |sample, index|
      message = "frame #{index} centre was #{sample.inspect}, expected yellow"
      expect(yellow_channel?(sample)).to eq(true), message
    end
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
