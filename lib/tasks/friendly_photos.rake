# frozen_string_literal: true

namespace :friendly_photos do
  desc 'Print web photo candidates for cases with no photo (read only; default 10 cases)'
  task :review_list, [:limit] => :environment do |_task, args|
    # Only turns the shell text into a number. FriendlyPhotoReviewList owns the
    # default and the allowed range, and its error message is shown as is.
    given = args[:limit].presence
    given = given.to_i if given&.match?(/\A[0-9]+\z/)
    options = given.nil? ? {} : { limit: given }

    puts FriendlyPhotoReviewList.call(**options)
  rescue FriendlyPhotoReviewList::InvalidLimit => e
    abort(e.message)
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
