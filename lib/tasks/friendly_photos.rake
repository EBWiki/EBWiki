# frozen_string_literal: true

namespace :friendly_photos do
  desc 'Print web photo candidates for cases with no photo (read only; default 10 cases)'
  task :review_list, %i[limit format] => :environment do |_task, args|
    # Only turns the shell text into a number. FriendlyPhotoReviewList owns the
    # default and the allowed range, and its error message is shown as is.
    given = args[:limit].presence
    given = given.to_i if given&.match?(/\A[0-9]+\z/)
    raw_format = args[:format].presence || ENV.fetch('FORMAT', nil).presence
    format = if raw_format
               raw_format.downcase.to_sym
             elsif $stdout.tty?
               :terminal
             else
               :markdown
             end
    formats = %i[terminal markdown]
    abort("format must be one of #{formats.join(', ')}") unless formats.include?(format)

    options = { format: format }
    options[:limit] = given unless given.nil?

    puts FriendlyPhotoReviewList.call(**options)
  rescue FriendlyPhotoReviewList::InvalidLimit => e
    abort(e.message)
  end
end
