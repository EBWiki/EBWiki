# frozen_string_literal: true

# Boot Rails for Playwright with address lookups disabled, including during seeding.
require_relative '../config/boot'
require 'rails'
require 'geocoder'

require 'geocoder/stores/active_record'

module GeocoderSkip
  def geocode
    nil
  end

  def fetch_coordinates
    nil
  end
end

Geocoder::Store::ActiveRecord.prepend(GeocoderSkip)

load File.expand_path('../bin/rails', __dir__)
