# frozen_string_literal: true

require 'net/http'
require 'uri'

module EBWiki
  class CaseAvatarBackfill
    class SourceError < StandardError; end

    # Read-only HTTP access to public legacy objects on blackopswiki.
    class LegacySource
      LEGACY_HOST = 'blackopswiki.s3.amazonaws.com'

      def exists?(key)
        object_status(key) == :present
      end

      def read(key)
        response = get(key)
        raise SourceError, "missing #{key} (HTTP #{response.code})" unless response.code.to_i == 200

        response.body
      end

      def content_type(key)
        head(key)['content-type']
      end

      def object_status(key)
        response = head(key)
        case response.code.to_i
        when 200 then :present
        when 404 then :missing
        else
          raise SourceError, "unexpected HTTP #{response.code} for #{key}"
        end
      rescue SocketError, Net::OpenTimeout, Net::ReadTimeout, Errno::ECONNREFUSED, EOFError => e
        raise SourceError, "could not read #{key}: #{e.class}"
      end

      private

      def head(key)
        uri = object_uri(key)
        http_start(uri) { |http| http.request(Net::HTTP::Head.new(uri)) }
      end

      def get(key)
        uri = object_uri(key)
        http_start(uri) { |http| http.request(Net::HTTP::Get.new(uri)) }
      end

      def http_start(uri, &)
        Net::HTTP.start(
          uri.host, uri.port, use_ssl: true, open_timeout: 15, read_timeout: 15, &
        )
      end

      def object_uri(key)
        path = key.to_s.split('/').map { |segment| URI::DEFAULT_PARSER.escape(segment) }.join('/')
        URI("https://#{LEGACY_HOST}/#{path}")
      end
    end
  end
end
