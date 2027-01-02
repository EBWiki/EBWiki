# frozen_string_literal: true

require 'net/http'
require 'uri'

module EBWiki
  class CaseAvatarBackfill
    # Read-only HTTP access to public legacy objects on blackopswiki.
    class LegacySource
      LEGACY_HOST = 'blackopswiki.s3.amazonaws.com'

      def exists?(key)
        head(key).code.to_i == 200
      rescue StandardError
        false
      end

      def read(key)
        response = get(key)
        raise "missing #{key} (#{response.code})" unless response.code.to_i == 200

        response.body
      end

      def content_type(key)
        head(key)['content-type']
      end

      private

      def head(key)
        uri = object_uri(key)
        Net::HTTP.start(uri.host, uri.port, use_ssl: true) do |http|
          http.request(Net::HTTP::Head.new(uri))
        end
      end

      def get(key)
        uri = object_uri(key)
        Net::HTTP.start(uri.host, uri.port, use_ssl: true) do |http|
          http.request(Net::HTTP::Get.new(uri))
        end
      end

      def object_uri(key)
        URI("https://#{LEGACY_HOST}/#{key}")
      end
    end
  end
end
