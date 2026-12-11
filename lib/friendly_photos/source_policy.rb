# frozen_string_literal: true

require 'uri'
require_relative 'hit'

module FriendlyPhotos
  class SourcePolicy
    WIKIMEDIA_IMAGE_HOSTS = %w[upload.wikimedia.org commons.wikimedia.org].freeze
    PAGE_HOSTS = (
      WIKIMEDIA_IMAGE_HOSTS +
      %w[
        en.wikipedia.org wikipedia.org flickr.com www.flickr.com openverse.org
        wordpress.org creativecommons.org
      ]
    ).freeze
    BLOCKED_HOST_FRAGMENTS = %w[
      mugshot arrests.org jailbase vinelink inmate-lookup offenderlookup
      capturenet booking.photo
    ].freeze
    BLOCKED_HOST_PATTERN = Regexp.union(BLOCKED_HOST_FRAGMENTS).freeze
    BLOCKED_TEXT = /
      mugshots?\.com|arrests\.org|jailbase|vinelink|inmate.?lookup|
      offender.?lookup|booking.?database
    /ix

    def self.excluded_hit?(hit)
      blocked_target?(hit.image_url) || blocked_page_url?(hit.page_url) ||
        blocked_text?([hit.title, hit.description, hit.source].join(' '))
    end

    def self.allowed_image_url?(url)
      host = usable_host(url)
      return false if host.nil?

      wikimedia_image_host?(host) || flickr_image_host?(host)
    end

    def self.reviewed_portrait_url(value)
      url = value.to_s
      url if allowed_image_url?(url)
    end

    def self.allowed_page_url?(url)
      host = usable_host(url)
      return false if host.nil?

      page_host?(host)
    end

    def self.allowed_attach_url?(url)
      allowed_image_url?(url)
    end

    def self.blocked_text?(text)
      text.to_s.match?(BLOCKED_TEXT)
    end

    def self.commons_file_url?(url)
      uri = https_uri(url)
      uri&.host == 'upload.wikimedia.org' && uri.path.start_with?('/wikipedia/commons/')
    end

    def self.usable_host(url)
      host = https_host_name(url)
      return if host.to_s.empty?
      return if blocked_text?(url.to_s) || host.match?(BLOCKED_HOST_PATTERN)

      host
    end

    def self.https_host_name(url)
      https_uri(url)&.host.to_s.downcase
    end

    def self.http_host_name(url)
      uri = URI.parse(url.to_s.strip)
      return '' unless uri.is_a?(URI::HTTP)
      return '' if uri.userinfo

      uri.host.to_s.downcase
    rescue URI::InvalidURIError
      ''
    end

    def self.https_uri(url)
      uri = URI.parse(url.to_s.strip)
      return unless uri.is_a?(URI::HTTPS)
      return if uri.userinfo

      uri
    rescue URI::InvalidURIError
      nil
    end

    def self.blocked_target?(url)
      usable_host(url).nil?
    end

    def self.blocked_page_url?(url)
      cleaned = url.to_s.strip
      return false if cleaned.empty?

      host = http_host_name(cleaned)
      return false if host.empty?

      blocked_text?(cleaned) || host.match?(BLOCKED_HOST_PATTERN)
    end

    def self.wikimedia_image_host?(host)
      WIKIMEDIA_IMAGE_HOSTS.include?(host)
    end

    def self.flickr_image_host?(host)
      host.end_with?('.staticflickr.com')
    end

    def self.page_host?(host)
      PAGE_HOSTS.include?(host) || host.end_with?('.flickr.com')
    end

    private_class_method :usable_host, :https_host_name, :http_host_name, :https_uri,
                         :blocked_target?, :blocked_page_url?,
                         :wikimedia_image_host?, :flickr_image_host?, :page_host?
  end
end
