# frozen_string_literal: true

require_relative 'mugshot'
require_relative 'rights_path'
require_relative 'source_policy'

module FriendlyPhotos
  class ApplyCandidate
    Outcome = Struct.new(:success, :error, keyword_init: true)

    CHECKS = %i[
      mugshot_rejection rights_url_rejection missing_rights_rejection host_rejection
    ].freeze

    def call(hit:)
      reason = rejection_reason(hit)
      Outcome.new(success: reason.nil?, error: reason)
    end

    private

    def rejection_reason(hit)
      CHECKS.lazy.filter_map { |check| send(check, hit) }.first
    end

    def mugshot_rejection(hit)
      return unless Mugshot.likely?(hit)

      'This is not a healthy profile picture and cannot be applied.'
    end

    def rights_url_rejection(hit)
      return unless RightsPath.invalid_submitted_url?(hit)

      RightsPath::INVALID_URL_ERROR
    end

    def missing_rights_rejection(hit)
      return if RightsPath.recorded?(hit)

      'That candidate has no recorded license or rights path.'
    end

    def host_rejection(hit)
      return if SourcePolicy.allowed_attach_url?(hit.image_url)

      'That image is not from an allowed Wikimedia or Openverse host.'
    end
  end
end
