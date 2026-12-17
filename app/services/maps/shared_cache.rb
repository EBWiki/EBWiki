# frozen_string_literal: true

module Maps
  # Reads a cache key from the shared store, past the request-local copy Rails keeps.
  #
  # Rails wraps each request in a local cache for stores such as Redis and Memcached: the first
  # read of a key is kept in memory, and later reads in the same request return that copy even
  # after another request wrote a newer value. Code that reads a key twice to see what changed in
  # between, as {Maps::CasePinSource} does before it writes, needs the store's current value. A
  # local cache block starts with an empty copy and restores the request's own when it ends, so a
  # read inside one reaches the store and leaves the request's copy as it was.
  #
  # @example
  #   Maps::SharedCache.read(Rails.cache, 'maps/case_pins/v1/generation', raw: true)
  module SharedCache
    # @param cache [ActiveSupport::Cache::Store]
    # @param key [String]
    # @param options [Hash] passed on to the store's read
    # @return [Object, nil] the value the store holds now
    def self.read(cache, key, **options)
      return cache.read(key, **options) unless cache.respond_to?(:with_local_cache)

      cache.with_local_cache { cache.read(key, **options) }
    end
  end
end
