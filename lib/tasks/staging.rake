# frozen_string_literal: true

# The library is required inside each task: it defines models, which cannot load
# before the Rails environment does, and every rake command reads this file.
namespace :staging do
  desc 'Scrub user emails, password hashes, tokens, IPs and logs (staging and test only)'
  task scrub_users: :environment do
    require 'staging_user_scrub'
    puts StagingUserScrub.new.call.summary
  rescue StagingUserScrub::RefusedError, StagingUserScrub::LeftoverDataError => e
    abort e.message
  end

  desc 'Report remaining user personal data without changing anything'
  task scrub_users_check: :environment do
    require 'staging_user_scrub'
    report = StagingUserScrub.new.report
    puts report.summary
    abort 'Personal data found' unless report.clean?
  end
end
