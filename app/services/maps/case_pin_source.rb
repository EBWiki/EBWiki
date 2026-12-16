# frozen_string_literal: true

module Maps
  # Supplies the pins for every case that has a location, cached.
  #
  # The scope, cache and route helpers are passed in, so tests can use an in-memory cache and a
  # plain relation without stubbing globals.
  #
  # @example
  #   Maps::CasePinSource.new.payload # => [{ lat:, lng:, title:, city:, url: }, ...]
  class CasePinSource
    # Bump the version when the payload shape changes, so old cached payloads are not served.
    CACHE_KEY = 'maps/case_pins/v1'
    CACHE_TTL = 12.hours

    # Drops the cached payload without building a source, for callers such as Case callbacks.
    #
    # @param cache [ActiveSupport::Cache::Store]
    # @return [void]
    def self.expire(cache: Rails.cache)
      cache.delete(CACHE_KEY)
    end

    # @param scope [#find_each] the cases to draw; defaults to cases with coordinates
    # @param cache [ActiveSupport::Cache::Store]
    # @param url_helpers [#case_path]
    def initialize(scope: Case.with_location, cache: Rails.cache,
                   url_helpers: Rails.application.routes.url_helpers)
      @scope = scope
      @cache = cache
      @url_helpers = url_helpers
    end

    # @return [Array<Hash{Symbol => Object}>] one hash per mappable case, cached for CACHE_TTL
    def payload
      @cache.fetch(CACHE_KEY, expires_in: CACHE_TTL) { pins.map(&:to_h) }
    end

    # Drops the cached payload, so the next {#payload} call reads the database.
    #
    # @return [void]
    def expire
      self.class.expire(cache: @cache)
    end

    private

    def pins
      @scope.select(:id, :slug, :title, :city, :latitude, :longitude)
            .find_each
            .filter_map { |record| CasePin.for_case(record, url_helpers: @url_helpers) }
    end
  end
end
