# frozen_string_literal: true

namespace :friendly_photos do
  desc 'Print web photo candidates for cases with no photo (read only; default 10 cases)'
  task :review_list, [:limit] => :environment do |_task, args|
    # Only turns the shell text into a number. FriendlyPhotoReviewList owns the
    # default and the allowed range, and its error message is shown as is.
    given = args[:limit].presence
    given = given.to_i if given&.match?(/\A[0-9]+\z/)
    options = { format: :terminal }
    options[:limit] = given unless given.nil?

    puts FriendlyPhotoReviewList.call(**options)
  rescue FriendlyPhotoReviewList::InvalidLimit => e
    abort(e.message)
  end
end
