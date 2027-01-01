# frozen_string_literal: true

require 'uri'
require_relative 'image_size'

module FriendlyPhotos
  # Reads the size an image is served at from its address, where image
  # servers spell it out ("resize=600,180", "width=1280&height=720",
  # "/w1200-h630-p/", "/1200x630/"), so most images need no download.
  module SizeHints
    QUERY_PAIRS = [%w[width height], %w[w h]].freeze
    PATH_SIZES = [%r{/w(\d{2,5})-h(\d{2,5})(?=[-/]|\z)}, %r{/(\d{2,5})x(\d{2,5})(?=/)}].freeze

    module_function

    # An ImageSize, or nil when the address names no size.
    def from_address(address)
      uri = URI(address.to_s)
      sides = from_query(uri.query.to_s) || from_path(uri.path.to_s)
      sides && ImageSize.new(*sides)
    rescue URI::Error, ArgumentError
      nil
    end

    def from_query(query)
      params = URI.decode_www_form(query).to_h
      resize = params['resize'].to_s.match(/\A(\d+),(\d+)\z/)&.captures
      pairs = QUERY_PAIRS.map { |pair| params.values_at(*pair) }
      sides = resize || pairs.find { |pair| pair.all?(/\A\d+\z/) }
      sides&.map(&:to_i)
    end

    def from_path(path)
      PATH_SIZES.each do |pattern|
        found = path.match(pattern)
        return found.captures.map(&:to_i) if found
      end
      nil
    end
  end
end
