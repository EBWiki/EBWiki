# frozen_string_literal: true

require Rails.root.join('lib/friendly_photos')

class FriendlyPhotoFinder
  USER_AGENT = 'EBWikiPhotos/1.0 (https://ebwiki.org; info@ebwiki.org)'

  # facts are the case's state and the year of its date, when it has them.
  def self.call(name:, city:, **facts, &)
    FriendlyPhotos::CandidateSearch.new(
      name: name,
      city: city,
      **facts,
      http: FriendlyPhotos::HttpClient.new(user_agent: USER_AGENT),
      reporter: FriendlyPhotos::ErrorReporter.new(
        logger: Rails.logger,
        notifier: FriendlyPhotoRollbar.new
      )
    ).call(&)
  end
end
