# frozen_string_literal: true

require 'staging_user_scrub'

namespace :staging do
  desc 'Scrub user emails, password hashes, tokens, IPs and visit details (staging and test only)'
  task scrub_users: :environment do
    report = StagingUserScrub.new.call
    puts report.summary
    abort 'Scrub left personal data behind' unless report.clean?
  rescue StagingUserScrub::RefusedError => e
    abort e.message
  end

  desc 'Report remaining user personal data without changing anything'
  task scrub_users_check: :environment do
    report = StagingUserScrub.new.report
    puts report.summary
    abort 'Personal data found' unless report.clean?
  end
end
