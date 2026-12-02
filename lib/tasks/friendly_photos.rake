# frozen_string_literal: true

namespace :friendly_photos do
  desc 'Print web photo candidates for cases with no photo, for review (read only; default 10 cases)'
  task :review_list, [:limit] => :environment do |_task, args|
    limit = Integer(args[:limit].presence || FriendlyPhotoReviewList::DEFAULT_LIMIT, exception: false)
    abort("limit must be a whole number from 1 to #{FriendlyPhotoReviewList::MAX_LIMIT}") unless
      limit&.between?(1, FriendlyPhotoReviewList::MAX_LIMIT)

    puts FriendlyPhotoReviewList.call(limit: limit)
  end
end
