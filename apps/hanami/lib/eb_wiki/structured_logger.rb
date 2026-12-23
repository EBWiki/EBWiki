# frozen_string_literal: true

require "json"
require "time"

module EbWiki
  # One JSON object per line on stdout. Callers pass fields, never raw secrets.
  class StructuredLogger
    def self.info(payload)
      write("info", payload)
    end

    def self.error(payload)
      write("error", payload)
    end

    def self.write(level, payload)
      line = {"time" => Time.now.utc.iso8601(3), "level" => level}.merge(stringify(payload))
      $stdout.puts(JSON.generate(line))
    end

    def self.stringify(payload)
      payload.each_with_object({}) do |(key, value), result|
        result[key.to_s] = value.is_a?(Hash) ? stringify(value) : value
      end
    end
  end
end
