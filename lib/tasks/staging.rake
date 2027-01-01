# frozen_string_literal: true

require 'staging_user_scrub'

namespace :staging do
  desc 'Replace user emails, names and profile fields; clear passwords, tokens and IPs ' \
       '(staging and test only)'
  task scrub_users: :environment do
    report = StagingUserScrub.new.call
    puts report.summary
    abort 'Scrub left personal data behind' unless report.clean?
  rescue StagingUserScrub::RefusedError => e
    abort e.message
  end

  desc 'Report remaining user personal data without changing anything'
  task scrub_users_check: :environment do
    report = StagingUserScrub.new.check
    puts report.summary
    abort 'Personal data found' unless report.clean?
  rescue StagingUserScrub::RefusedError => e
    abort e.message
  end
end
