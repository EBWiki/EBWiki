# frozen_string_literal: true

require_relative 'rights_path'

module FriendlyPhotos
  # Sorts a photo's recorded license into free to reuse, not free, or unknown.
  # "Not free" covers fair-use and other non-free files: they may only be
  # linked or used under the owner's terms, which is a rights call for a person.
  #
  # Non-commercial licenses (CC BY-NC and its variants) count as free only for
  # a site that isn't commercial, which the caller says with
  # non_commercial_ok. EBWiki is a non-commercial site.
  module ImageRights
    FREE_TERMS = [
      'cc[ -]?by', 'cc[ -]?0', 'cc0', 'creative commons', 'public domain', 'pd[- ]',
      'no restrictions', 'gfdl', 'attribution'
    ].freeze
    FREE = /\b(#{FREE_TERMS.join('|')})/i
    NOT_FREE = /(non[- ]?free|fair use|all rights reserved|copyrighted)/i
    NON_COMMERCIAL = /\bnc\b|non[- ]?commercial/i
    NO_DERIVATIVES = /\bnd\b|no[- ]?deriv/i
    SHARE_ALIKE = /\bsa\b|share[- ]?alike/i

    def self.status(hit, non_commercial_ok: false)
      label = RightsPath.license_label(hit)
      return 'not_free' if NOT_FREE.match?(label)
      return non_commercial_status(non_commercial_ok) if NON_COMMERCIAL.match?(label)
      return 'free' if FREE.match?(label)

      'unknown'
    end

    def self.non_commercial_status(allowed)
      allowed ? 'free' : 'not_free'
    end

    # What the license asks of a reuser, in plain words, beyond credit.
    def self.conditions(hit)
      label = RightsPath.license_label(hit)
      [
        ('non-commercial use only' if NON_COMMERCIAL.match?(label)),
        ('no changes: show it whole, no cropping' if NO_DERIVATIVES.match?(label)),
        ('share changes under the same license' if SHARE_ALIKE.match?(label))
      ].compact.join('; ')
    end
  end
end
