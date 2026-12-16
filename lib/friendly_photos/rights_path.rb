# frozen_string_literal: true

require_relative 'source_policy'

module FriendlyPhotos
  class RightsPath
    INVALID_URL_ERROR = 'That candidate has an invalid rights path URL.'
    # Shown on a Wikipedia portrait whose rights could not be looked up. It
    # names where the image came from, not a license, so it never counts as one.
    UNRESOLVED_LABEL = 'Wikipedia page image'
    # Every reviewed-photo history comment starts with this. CaseVersion uses
    # it to keep photo choices apart from ordinary edits.
    ATTACH_COMMENT_PREFIX = 'Applied reviewed profile picture'

    def self.sanitize_url(url)
      cleaned = url.to_s.strip
      return if cleaned.empty?
      return unless SourcePolicy.allowed_page_url?(cleaned)

      cleaned
    end

    def self.recorded?(hit)
      !license_label(hit).empty? || !sanitize_url(hit.license_url).nil?
    end

    def self.invalid_submitted_url?(hit)
      !hit.license_url.to_s.strip.empty? && sanitize_url(hit.license_url).nil?
    end

    def self.history_fragment(hit)
      [license_label(hit), sanitize_url(hit.license_url)].compact.reject(&:empty?).join('; ')
    end

    def self.attach_comment(hit)
      name = hit.title.to_s.gsub(/[\r\n]+/, ' ').strip
      "#{ATTACH_COMMENT_PREFIX} '#{name}' (#{history_fragment(hit)})."
    end

    def self.license_label(hit)
      label = hit.license.to_s.strip
      label == UNRESOLVED_LABEL ? '' : label
    end
  end
end
