# frozen_string_literal: true

module Maps
  # Supplies the pins for every case that has a location, cached.
  #
  # The scope, cache and route helpers are passed in, so tests can use an in-memory cache and a
  # plain relation without stubbing globals.
  #
  # The payload lives under one key per scope, next to the generation number it was built for.
  # The key carries a digest of the scope's SQL, so a source for a narrower scope never serves
  # or overwrites the full map's pins. All scopes share one generation. {.expire}
  # moves the generation on. A read serves the stored pins only when their generation is the
  # current one, and otherwise rebuilds them. A request that read the cases before an edit and
  # writes after it stores the old generation, so the next read rebuilds instead of serving it.
  # Using one key per scope means retired payloads are overwritten, not left behind in a file
  # cache.
  #
  # The stored pins also carry a fingerprint of the cases they were built from: a digest the
  # database computes over every pin column of every case in the scope. A read rebuilds when the
  # fingerprint no longer matches, so a removed or edited case leaves the map even when nothing
  # moved the generation on, for example when a writer stopped between committing the change and
  # expiring the cache, or an older build without the Case callback made the change. The digest
  # reads the pin columns themselves, so it does not depend on update times.
  #
  # The fingerprint reads every located case, so a read that served pins verified within the
  # last {FINGERPRINT_RECHECK_INTERVAL} trusts them without computing it again. A change made
  # through the Case callbacks still shows at once, because it moves the generation on; only a
  # change that skipped them can wait up to that interval. A check renews only the check time,
  # never the payload's lifetime, so pins are rebuilt {CACHE_TTL} after they were built however
  # often they are read.
  #
  # Each entry is stamped with the time its read began, before it looked at the database, so the
  # interval counts from what the database showed, not from when a slow read finished writing.
  # A read does not write over an entry for the same generation that another read checked later.
  # The cache offers no compare-and-swap, so two writes can still cross; the stamp keeps the
  # older one trusted for at most the interval after its own database read.
  #
  # Every read goes to the shared store through {Maps::SharedCache.read}. Rails gives each
  # request a local copy of the keys it has read from a Redis or Memcached cache, so without
  # that the check before a write would see this request's first read again, not what another
  # request wrote since.
  #
  # @example
  #   Maps::CasePinSource.new.payload # => [{ lat:, lng:, title:, city:, url: }, ...]
  class CasePinSource
    # Bump the version when the payload shape changes, so old cached payloads are not served.
    # Each source stores its pins under this prefix plus a digest of its scope; see {#cache_key}.
    CACHE_KEY = 'maps/case_pins/v1'
    GENERATION_KEY = "#{CACHE_KEY}/generation".freeze
    CACHE_TTL = 12.hours
    # How long a fingerprint check vouches for the stored pins before the next read checks again.
    FINGERPRINT_RECHECK_INTERVAL = 1.minute
    # Every column a pin reads, as one JSON array per case. JSON quotes and escapes each value, so
    # moving text from one column to another always changes the fingerprint.
    FINGERPRINT_ROW_SQL = <<~SQL.squish.freeze
      json_build_array(cases.id, cases.slug, cases.title, cases.city,
                       cases.latitude, cases.longitude)::text
    SQL
    # The database's digest of those rows in id order. {#payload} computes the same digest in Ruby
    # from the rows it builds the pins from.
    FINGERPRINT_SQL = "md5(string_agg(#{FINGERPRINT_ROW_SQL}, ',' ORDER BY cases.id))".freeze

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
    # When the cache refuses the write, the current time is returned unwritten. A generation no
    # payload was stored for means the next read rebuilds from the database.
    #
    # @param cache [ActiveSupport::Cache::Store]
    # @param error_reporter [#report] receives a failed write as a handled warning
    # @return [Integer]
    def self.generation(cache: Rails.cache, error_reporter: Rails.error)
      current = SharedCache.read(cache, GENERATION_KEY, raw: true)
      return current.to_i if current

      now = Process.clock_gettime(Process::CLOCK_REALTIME, :microsecond)
      SharedCache.write(cache, GENERATION_KEY, now, error_reporter:, raw: true, unless_exist: true)
      (SharedCache.read(cache, GENERATION_KEY, raw: true) || now).to_i
    end

    # @param scope [ActiveRecord::Relation] the cases to draw; defaults to cases with coordinates
    # @param cache [ActiveSupport::Cache::Store]
    # @param url_helpers [#case_path]
    # @param clock [#current] tells when the stored pins were last checked against the database
    # @param error_reporter [#report] receives cache writes that fail; the pins are still returned
    def initialize(scope: Case.with_location, cache: Rails.cache,
                   url_helpers: Rails.application.routes.url_helpers, clock: Time,
                   error_reporter: Rails.error)
      @scope = scope
      @cache = cache
      @error_reporter = error_reporter
      @url_helpers = url_helpers
      @clock = clock
      @cache_key = "#{CACHE_KEY}/#{Digest::SHA256.hexdigest(scope.to_sql).first(16)}"
    end

    # @return [String] where this source stores its pins: {CACHE_KEY} plus a digest of the scope's
    #   SQL, so sources with different scopes never share a payload
    attr_reader :cache_key

    # @return [Array<Hash{Symbol => Object}>] one hash per mappable case, cached for CACHE_TTL
    def payload
      observed_at = @clock.current
      generation = self.class.generation(cache: @cache, error_reporter: @error_reporter)
      stored = SharedCache.read(@cache, cache_key)
      return stored[:pins] if recently_checked?(stored, generation)
      return recheck(stored, observed_at:) if within_lifetime?(stored) &&
                                              current?(stored, generation:, fingerprint:)

      rows = pin_rows
      store(generation:, fingerprint: digest(rows), pins: pins_for(rows),
            built_at: observed_at, checked_at: observed_at)
    end

    # Retires the cached payload, so the next {#payload} call reads the database.
    #
    # @return [void]
    def expire
      self.class.expire(cache: @cache)
    end

    # Changes whenever a case is added to, removed from or edited within the scope. A rebuild
    # stores the digest of the very rows it built the pins from, read in the same query, so the
    # stored fingerprint always describes the stored pins.
    #
    # @return [String, nil] an MD5 digest of the pin columns of every case, in id order; nil when
    #   the scope is empty
    def fingerprint
      scoped_cases.pick(Arel.sql(FINGERPRINT_SQL))
    end

    private

    def current?(stored, version)
      stored.is_a?(Hash) && stored.slice(:generation, :fingerprint) == version
    end

    def recently_checked?(stored, generation)
      return false unless stored.is_a?(Hash) && stored[:generation] == generation

      checked_at = stored[:checked_at]
      checked_at.is_a?(Time) && checked_at > @clock.current - FINGERPRINT_RECHECK_INTERVAL &&
        checked_at <= @clock.current
    end

    # A payload with no build time, or one from the future, is not trusted.
    def within_lifetime?(stored)
      built_at = stored.is_a?(Hash) && stored[:built_at]
      built_at.is_a?(Time) && built_at <= @clock.current && remaining_lifetime(built_at).positive?
    end

    def remaining_lifetime(built_at)
      built_at + CACHE_TTL - @clock.current
    end

    # Notes that the stored pins still match the database, so reads within the recheck interval
    # skip the fingerprint. The entry keeps its build time, so it still expires CACHE_TTL after
    # it was built. If the generation moved on meanwhile, the next read rebuilds anyway.
    def recheck(stored, observed_at:)
      store(**stored.slice(:generation, :fingerprint, :pins, :built_at), checked_at: observed_at)
    end

    # Writes the entry and returns its pins. The pins are returned unwritten when their lifetime
    # ran out while the database was read, since the cache refuses a negative lifetime, or when
    # another read already stored a later check of the same generation. A write the cache
    # refuses is reported, and the pins are still returned.
    def store(generation:, fingerprint:, pins:, built_at:, checked_at:)
      lifetime = remaining_lifetime(built_at)
      if lifetime.positive? && !checked_later?(generation, checked_at)
        entry = { generation:, fingerprint:, pins:, built_at:, checked_at: }
        SharedCache.write(@cache, cache_key, entry, error_reporter: @error_reporter,
                                                    expires_in: lifetime)
      end
      pins
    end

    # A check time ahead of the clock is not trusted, so it never blocks a write. The read goes to
    # the shared store, so it sees a check another request stored after this one began.
    def checked_later?(generation, checked_at)
      stored = SharedCache.read(@cache, cache_key)
      return false unless stored.is_a?(Hash) && stored[:generation] == generation

      later = stored[:checked_at]
      later.is_a?(Time) && later > checked_at && later <= @clock.current
    end

    # One query, so the rows and their fingerprint come from the same database snapshot.
    def pin_rows
      scoped_cases.select(:id, :slug, :title, :city, :latitude, :longitude,
                          Arel.sql("#{FINGERPRINT_ROW_SQL} AS fingerprint_row"))
                  .order(:id)
                  .to_a
    end

    # The cases in the scope, read through a subquery, so an order and limit in the scope pick
    # the cases before the pins and the fingerprint are read in id order.
    def scoped_cases
      @scope.klass.where(id: @scope.unscope(:select).select(:id))
    end

    def pins_for(rows)
      rows.filter_map { |record| CasePin.for_case(record, url_helpers: @url_helpers)&.to_h }
    end

    def digest(rows)
      return if rows.empty?

      Digest::MD5.hexdigest(rows.map(&:fingerprint_row).join(','))
    end
  end
end
