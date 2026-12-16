# frozen_string_literal: true

module Maps
  # Supplies the pins for every case that has a location, cached.
  #
  # The scope, cache and route helpers are passed in, so tests can use an in-memory cache and a
  # plain relation without stubbing globals.
  #
  # The payload is stored under a key that carries a generation number. {.expire} moves the
  # generation on instead of deleting the payload. A request that read the cases before an edit
  # and writes its payload after the edit then writes under the old generation, which no later
  # request reads, so it cannot bring the old pins back.
  #
  # @example
  #   Maps::CasePinSource.new.payload # => [{ lat:, lng:, title:, city:, url: }, ...]
  class CasePinSource
    # Bump the version when the payload shape changes, so old cached payloads are not served.
    CACHE_KEY = 'maps/case_pins/v1'
    GENERATION_KEY = "#{CACHE_KEY}/generation".freeze
    CACHE_TTL = 12.hours

    # Retires the cached payload without building a source, for callers such as Case callbacks.
    #
    # @param cache [ActiveSupport::Cache::Store]
    # @return [void]
    def self.expire(cache: Rails.cache)
      generation(cache)
      cache.increment(GENERATION_KEY)
    end

    # The key the current payload is stored under.
    #
    # @param cache [ActiveSupport::Cache::Store]
    # @return [String]
    def self.cache_key(cache: Rails.cache)
      "#{CACHE_KEY}/g#{generation(cache)}"
    end

    # A missing generation starts from the current time in microseconds, not zero, so a
    # generation counter the cache evicted never comes back to a number an old payload used.
    def self.generation(cache)
      cache.read(GENERATION_KEY, raw: true) || begin
        start = Process.clock_gettime(Process::CLOCK_REALTIME, :microsecond)
        cache.write(GENERATION_KEY, start, raw: true, unless_exist: true)
        cache.read(GENERATION_KEY, raw: true)
      end
    end
    private_class_method :generation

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
      @cache.fetch(self.class.cache_key(cache: @cache), expires_in: CACHE_TTL) { pins.map(&:to_h) }
    end

    # Retires the cached payload, so the next {#payload} call reads the database.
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
