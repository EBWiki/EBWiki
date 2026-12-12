# frozen_string_literal: true

namespace :friendly_photos do
  desc 'Print web photo candidates for cases with no photo (read only; default 10 cases)'
  task :review_list, [:limit] => :environment do |_task, args|
    max = FriendlyPhotoReviewList::MAX_LIMIT
    given = args[:limit].presence || FriendlyPhotoReviewList::DEFAULT_LIMIT.to_s
    limit = given.to_i if given.match?(/\A[0-9]+\z/)
    abort("limit must be a whole number from 1 to #{max}") unless limit&.between?(1, max)

    puts FriendlyPhotoReviewList.call(limit: limit)
  end
end

namespace :friendly_photos do
  desc 'Print every case and its people as JSON lines (read only)'
  task :export_cases, [:source] => :environment do |_task, args|
    source = args[:source].presence || ENV.fetch('EXPORT_SOURCE', 'database')
    $stdout.sync = true
    FriendlyPhotoCaseExport.call(source: source)
  end
end
