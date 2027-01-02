# frozen_string_literal: true

require 'marcel'

# libvips helpers for case avatar versions (PNG text strips on older libvips).
module AvatarVipsProcessing
  module_function

  def strip_png_text_fields(image)
    image.mutate do |mutable|
      image.get_fields.grep(/\Apng-/).each { |field| mutable.remove!(field) }
    end
  end

  def image_gif?(path)
    Marcel::MimeType.for(Pathname.new(path.to_s)) == 'image/gif'
  end

  def animated_gif?(path)
    return false unless image_gif?(path)

    Vips::Image.new_from_file(path, access: :sequential).get('n-pages').to_i > 1
  rescue Vips::Error, StandardError
    false
  end

  def convert_to_srgb(image)
    if image.get_typeof('icc-profile-data') != 0
      image.icc_transform('srgb', embedded: true, intent: :relative)
    elsif image.interpretation != :srgb
      image.colourspace(:srgb)
    else
      image
    end
  rescue Vips::Error
    image.colourspace(:srgb)
  end
end
