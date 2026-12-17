# frozen_string_literal: true

module Maps
  # Reads a cache key from the shared store, past the request-local copy Rails keeps, and writes
  # one without letting a cache failure stop the caller.
  #
  # Rails wraps each request in a local cache for stores such as Redis and Memcached: the first
  # read of a key is kept in memory, and later reads in the same request return that copy even
  # after another request wrote a newer value. Code that reads a key twice to see what changed in
  # between, as {Maps::CasePinSource} does before it writes, needs the store's current value. A
  # local cache block starts with an empty copy and restores the request's own when it ends, so a
  # read inside one reaches the store and leaves the request's copy as it was.
  #
  # A file cache on a full or read-only disk raises on write. {.write} reports that instead, so
  # the caller can carry on with what it read from the database.
  #
  # @example
  #   Maps::SharedCache.read(Rails.cache, 'maps/case_pins/v1/generation', raw: true)
  #   Maps::SharedCache.write(Rails.cache, 'maps/case_pins/v1/generation', 1, raw: true)
  module SharedCache
    # @param cache [ActiveSupport::Cache::Store]
    # @param key [String]
    # @param ** passed on to the store's read, such as raw: true
    # @return [Object, nil] the value the store holds now
    def self.read(cache, key, **)
      return cache.read(key, **) unless cache.respond_to?(:with_local_cache)

      cache.with_local_cache { cache.read(key, **) }
    end

    # @param cache [ActiveSupport::Cache::Store]
    # @param key [String]
    # @param value [Object]
    # @param error_reporter [#report] receives a failed write as a handled warning
    # @param ** passed on to the store's write, such as expires_in:
    # @return [Object, nil] what the store's write returned; nil when it raised
    def self.write(cache, key, value, error_reporter: Rails.error, **)
      cache.write(key, value, **)
    rescue StandardError => e
      error_reporter.report(e, handled: true, severity: :warning, context: { cache_key: key })
      nil
    end
  end
end
