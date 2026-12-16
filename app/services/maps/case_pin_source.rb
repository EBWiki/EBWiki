# frozen_string_literal: true

module Maps
  # Supplies the pins for every case that has a location, cached.
  #
  # The scope, cache and route helpers are passed in, so tests can use an in-memory cache and a
  # plain relation without stubbing globals.
  #
  # The payload lives under one key, next to the generation number it was built for. {.expire}
  # moves the generation on. A read serves the stored pins only when their generation is the
  # current one, and otherwise rebuilds them. A request that read the cases before an edit and
  # writes after it stores the old generation, so the next read rebuilds instead of serving it.
  # Using one key means retired payloads are overwritten, not left behind in a file cache.
  #
  # The stored pins also carry a fingerprint of the cases they were built from: a digest the
  # database computes over every pin column of every case in the scope. A read rebuilds when the
  # fingerprint no longer matches, so a removed or edited case leaves the map even when nothing
  # moved the generation on, for example when a writer stopped between committing the change and
  # expiring the cache, or an older build without the Case callback made the change. The digest
  # reads the pin columns themselves, so it does not depend on update times.
  #
  # @example
  #   Maps::CasePinSource.new.payload # => [{ lat:, lng:, title:, city:, url: }, ...]
  class CasePinSource
    # Bump the version when the payload shape changes, so old cached payloads are not served.
    CACHE_KEY = 'maps/case_pins/v1'
    GENERATION_KEY = "#{CACHE_KEY}/generation".freeze
    CACHE_TTL = 12.hours
    # Every column a pin reads, as one JSON array per case, digested in id order by the database.
    # JSON quotes and escapes each value, so moving text from one column to another always
    # changes the digest.
    FINGERPRINT_SQL = <<~SQL.squish.freeze
      md5(string_agg(json_build_array(cases.id, cases.slug, cases.title, cases.city,
                                      cases.latitude, cases.longitude)::text, ',' ORDER BY cases.id))
    SQL

    # Retires the cached payload without building a source, for callers such as Case callbacks.
    #
    # @param cache [ActiveSupport::Cache::Store]
    # @return [void]
    def self.expire(cache: Rails.cache)
      generation(cache:)
      cache.increment(GENERATION_KEY)
    end

    # The generation the cached payload must match to be served. A missing generation starts
    # from the current time in microseconds, not zero, so a counter the cache evicted never comes
    # back to a number an old payload used.
    #
    # @param cache [ActiveSupport::Cache::Store]
    # @return [Integer]
    def self.generation(cache: Rails.cache)
      current = cache.read(GENERATION_KEY, raw: true)
      return current.to_i if current

      start = Process.clock_gettime(Process::CLOCK_REALTIME, :microsecond)
      cache.write(GENERATION_KEY, start, raw: true, unless_exist: true)
      cache.read(GENERATION_KEY, raw: true).to_i
    end

    # @param scope [ActiveRecord::Relation] the cases to draw; defaults to cases with coordinates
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
      version = { generation: self.class.generation(cache: @cache), fingerprint: }
      stored = @cache.read(CACHE_KEY)
      return stored[:pins] if current?(stored, version)

      pins.map(&:to_h).tap do |fresh|
        @cache.write(CACHE_KEY, version.merge(pins: fresh), expires_in: CACHE_TTL)
      end
    end

    # Retires the cached payload, so the next {#payload} call reads the database.
    #
    # @return [void]
    def expire
      self.class.expire(cache: @cache)
    end

    # Changes whenever a case is added to, removed from or edited within the scope.
    #
    # @return [String, nil] an MD5 digest of the pin columns of every case, in id order; nil when
    #   the scope is empty
    def fingerprint
      @scope.unscope(:order, :select).pick(Arel.sql(FINGERPRINT_SQL))
    end

    private

    def current?(stored, version)
      stored.is_a?(Hash) && stored.slice(:generation, :fingerprint) == version
    end

    def pins
      @scope.select(:id, :slug, :title, :city, :latitude, :longitude)
            .find_each
            .filter_map { |record| CasePin.for_case(record, url_helpers: @url_helpers) }
    end
  end
end
