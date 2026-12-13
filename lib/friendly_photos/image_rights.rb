# frozen_string_literal: true

require_relative 'rights_path'

module FriendlyPhotos
  # Sorts a photo's recorded license into free to reuse, not free, or unknown.
  # "Not free" covers fair-use and other non-free files: they may only be
  # linked or used under the owner's terms, which is a rights call for a person.
  module ImageRights
    FREE_TERMS = [
      'cc[ -]?by', 'cc[ -]?0', 'cc0', 'creative commons', 'public domain', 'pd[- ]',
      'no restrictions', 'gfdl', 'attribution'
    ].freeze
    FREE = /\b(#{FREE_TERMS.join('|')})/i
    NOT_FREE = /(non[- ]?free|fair use|all rights reserved|copyrighted)/i

    def self.status(hit)
      label = RightsPath.license_label(hit)
      return 'not_free' if NOT_FREE.match?(label)
      return 'free' if FREE.match?(label)

      'unknown'
    end
  end
end
