# frozen_string_literal: true

require_relative 'request_error'

module FriendlyPhotos
  # Finds the Internet Archive's saved copy of a page that is gone. Returns
  # the copy's raw address (the "id_" form, without the archive's toolbar),
  # or nil when there is no copy or the archive can't be reached.
  class WaybackLookup
    API = 'https://archive.org/wayback/available'
    SNAPSHOT = %r{\Ahttps?://web\.archive\.org/web/(\d{4,14})/(.+)\z}

    def initialize(http:)
      @http = http
    end

    def call(url)
      closest = @http.get_json(API, url: url).dig('archived_snapshots', 'closest')
      return nil unless usable?(closest)

      raw_address(closest['url'].to_s)
    rescue RequestError
      nil
    end

    private

    def usable?(closest)
      closest.is_a?(Hash) && closest['available'] && closest['status'].to_s == '200'
    end

    def raw_address(snapshot)
      match = SNAPSHOT.match(snapshot.sub(%r{\Ahttp://}, 'https://'))
      return nil if match.nil?

      "https://web.archive.org/web/#{match[1]}id_/#{match[2]}"
    end
  end
end
