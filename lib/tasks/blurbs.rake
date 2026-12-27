# frozen_string_literal: true

require 'blurb_html_stripper'

namespace :cases do
  desc 'Report or strip HTML in legacy case blurbs (dry run unless APPLY=1; LOG=change log path)'
  task strip_blurb_html: :environment do
    affected = BlurbHtmlStripper.affected_cases

    puts BlurbHtmlStripper.report(affected)

    if ENV['APPLY'] == '1'
      log_path = ENV.fetch('LOG') { BlurbHtmlStripper.default_log_path }
      begin
        puts BlurbHtmlStripper.apply!(affected, log_path: log_path)
      rescue BlurbHtmlStripper::LogExistsError => e
        abort e.message
      end
    else
      puts 'Dry run only. Set APPLY=1 to write changes.'
    end
  end

  desc 'Restore case blurbs from a strip_blurb_html change log (LOG required; APPLY=1 writes)'
  task restore_blurb_html: :environment do
    log_path = ENV.fetch('LOG') { abort 'Set LOG to a cases:strip_blurb_html change log.' }
    entries = BlurbHtmlStripper.read_log(log_path)

    puts BlurbHtmlStripper.restore_report(entries)

    if ENV['APPLY'] == '1'
      puts BlurbHtmlStripper.restore!(entries)
    else
      puts 'Dry run only. Set APPLY=1 to restore.'
    end
  end
end
