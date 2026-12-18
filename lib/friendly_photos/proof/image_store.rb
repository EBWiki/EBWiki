# frozen_string_literal: true

require 'fileutils'
require_relative '../request_error'
require_relative '../image_header'

module FriendlyPhotos
  module Proof
    # Downloads each entry's photo into a folder so the contact sheet can
    # show it, reads its width and height, and remembers why any photo could
    # not be fetched. A file too big to download whole is not shown, since
    # the browser would draw only its top part (error too_large).
    class ImageStore
      Result = Struct.new(:file, :error, :image_size, keyword_init: true)

      # fetcher: anything with #get(url) returning an object with #body and
      # #extension, raising RequestError on failure.
      def initialize(fetcher:, dir:)
        @fetcher = fetcher
        @dir = dir
      end

      def fetch(entry, index)
        return Result.new(error: 'not_shown') unless entry.show_image?

        save(@fetcher.get(entry.image_url), index)
      rescue RequestError => e
        Result.new(error: e.message)
      end

      private

      def save(image, index)
        size = ImageHeader.read(image.body.to_s.b)
        return Result.new(error: 'too_large', image_size: size) if image.cut_short

        FileUtils.mkdir_p(@dir)
        name = format('%<index>03d.%<ext>s', index: index, ext: image.extension)
        File.binwrite(File.join(@dir, name), image.body)
        Result.new(file: name, image_size: size)
      end
    end
  end
end
