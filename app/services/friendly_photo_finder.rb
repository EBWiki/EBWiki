# frozen_string_literal: true

require Rails.root.join('lib/friendly_photos')

class FriendlyPhotoFinder
  USER_AGENT = 'EBWikiPhotos/1.0 (https://ebwiki.org; info@ebwiki.org)'

  def self.call(name:, city:, &)
    FriendlyPhotos::CandidateSearch.new(
      name: name,
      city: city,
      http: FriendlyPhotos::HttpClient.new(user_agent: USER_AGENT),
      reporter: FriendlyPhotos::ErrorReporter.new(
        logger: Rails.logger,
        notifier: FriendlyPhotoRollbar.new
      )
    ).call(&)
  end
end
