# frozen_string_literal: true

require_relative 'plain_text'
require_relative 'rights_path'
require_relative 'source_policy'

module FriendlyPhotos
  # The credit a reused portrait has to carry: who made it, where it came
  # from and under which license. Built from a reviewed candidate before it is
  # saved, so only plain text and allowed HTTPS links reach the case record.
  class Attribution
    MAX_TEXT = 200
    FIELDS = %i[creator source_url license license_url].freeze

    attr_reader(*FIELDS)

    def self.from_hit(hit)
      new(
        creator: hit.author,
        source_url: hit.page_url,
        license: hit.license,
        license_url: hit.license_url
      )
    end

    def initialize(creator: nil, source_url: nil, license: nil, license_url: nil)
      @creator = clean_text(creator)
      @source_url = clean_url(source_url) { |url| SourcePolicy.allowed_page_url?(url) }
      @license = clean_text(license)
      @license_url = RightsPath.sanitize_url(license_url)
    end

    def to_h
      FIELDS.to_h { |field| [field, public_send(field)] }
    end

    def empty?
      to_h.values.all?(&:nil?)
    end

    private

    def clean_text(value)
      text = PlainText.strip(value)
      return if text.empty?

      text[0, MAX_TEXT]
    end

    def clean_url(value)
      url = value.to_s.strip
      return if url.empty?

      url if yield(url)
    end
  end
end
