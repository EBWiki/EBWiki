# frozen_string_literal: true

require Rails.root.join('lib/friendly_photos')

class FriendlyPhotoCandidateSigner
  def self.for(record)
    FriendlyPhotos::SignedCandidate.new(
      verifier: Rails.application.message_verifier(:friendly_photo_candidate),
      scope: "#{record.class.base_class.name}:#{record.id}"
    )
  end
end
