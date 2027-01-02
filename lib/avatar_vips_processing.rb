# frozen_string_literal: true

# libvips helpers for case avatar versions (PNG text strips on older libvips).
module AvatarVipsProcessing
  module_function

  def strip_png_text_fields(image)
    image.mutate do |mutable|
      image.get_fields.grep(/\Apng-/).each { |field| mutable.remove!(field) }
    end
  end

  def animated_gif?(path)
    return false unless File.extname(path).casecmp('.gif').zero?

    Vips::Image.new_from_file(path, access: :sequential).get('n-pages').to_i > 1
  rescue Vips::Error, StandardError
    false
  end
end
