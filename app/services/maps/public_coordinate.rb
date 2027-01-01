# frozen_string_literal: true

module Maps
  # Rounds coordinates for anonymous map feeds so named cases are not tied to
  # street-level geocodes derived from editors' address fields.
  module PublicCoordinate
    # One decimal place (~11 km); coarse enough for public JSON, still useful on a globe.
    PUBLIC_DECIMALS = 1

    def self.coarsen(latitude, longitude, decimals: PUBLIC_DECIMALS)
      [latitude.to_f.round(decimals), longitude.to_f.round(decimals)]
    end
  end
end
