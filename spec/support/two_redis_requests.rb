# frozen_string_literal: true

require 'securerandom'

# Two Redis cache stores sharing one namespace, standing in for two requests on staging's cache.
# Each keeps its own request-local copy of the keys it reads, as Rails gives every request, so
# specs can show what one request sees after the other writes. Uses REDIS_URL, which CI sets.
module TwoRedisRequests
  def with_two_redis_requests
    namespace = "two-redis-requests-#{SecureRandom.hex(8)}"
    url = ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379/1')
    first, second = Array.new(2) { ActiveSupport::Cache::RedisCacheStore.new(url:, namespace:) }
    yield first, second
  ensure
    first&.clear
  end
end
