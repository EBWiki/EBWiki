# frozen_string_literal: true

require_relative 'image_header'
require_relative 'size_hints'
require_relative 'request_error'

module FriendlyPhotos
  # Finds an image's size: from its address when the address names one,
  # otherwise by downloading it and reading the file's header. Each address
  # is looked up once per run. Safe to share between worker threads.
  class ImageSizeProbe
    # fetcher: #get(url) -> image with #body, raising RequestError
    def initialize(fetcher:)
      @fetcher = fetcher
      @sizes = {}
      @lock = Mutex.new
    end

    # An ImageSize, or nil when the size can't be found.
    def call(address)
      hinted = SizeHints.from_address(address)
      return hinted if hinted

      @lock.synchronize { return @sizes[address] if @sizes.key?(address) }
      size = download(address)
      @lock.synchronize { @sizes[address] = size }
    end

    private

    def download(address)
      ImageHeader.read(@fetcher.get(address).body)
    rescue RequestError
      nil
    end
  end
end
