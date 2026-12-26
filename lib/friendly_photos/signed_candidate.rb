# frozen_string_literal: true

module FriendlyPhotos
  # Signs the fields of a candidate the server listed, so the attach step
  # only accepts that candidate, for the same case, within the time limit.
  # Pass any verifier with the ActiveSupport::MessageVerifier interface.
  class SignedCandidate
    LIFETIME = 3600

    def initialize(verifier:, scope:, lifetime: LIFETIME)
      @verifier = verifier
      @scope = scope
      @lifetime = lifetime
    end

    def token(fields)
      payload = fields.to_h.transform_keys(&:to_s)
      @verifier.generate(payload, purpose: purpose, expires_in: @lifetime)
    end

    def read(token)
      return if token.to_s.empty?

      payload = @verifier.verified(token.to_s, purpose: purpose)
      payload.transform_keys(&:to_sym) if payload.is_a?(Hash)
    end

    private

    def purpose
      "friendly_photo:#{@scope}"
    end
  end
end
