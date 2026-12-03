# frozen_string_literal: true

port ENV.fetch("PORT") { ENV.fetch("HANAMI_PORT", 2300) }
environment ENV.fetch("HANAMI_ENV", "development")

max_threads = Integer(ENV.fetch("HANAMI_MAX_THREADS", 5))
min_threads = Integer(ENV.fetch("HANAMI_MIN_THREADS", max_threads))
threads min_threads, max_threads

workers Integer(ENV.fetch("HANAMI_WEB_CONCURRENCY", 0))
