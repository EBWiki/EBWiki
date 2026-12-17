# frozen_string_literal: true

require 'shooting_records'

namespace :shooting_records do
  desc 'Read-only: compare a shooting records CSV with EBWiki and write a report CSV'
  task :compare, %i[input report] => :environment do |_task, args|
    abort 'Usage: rake "shooting_records:compare[input.csv,report.csv]"' if args[:report].blank?

    puts ShootingRecords::TaskRunner.compare(args[:input], args[:report])
  end

  desc 'Create cases for report rows marked "import". Dry run unless CONFIRM=import'
  task :import, %i[report] => :environment do |_task, args|
    usage = 'Usage: rake "shooting_records:import[report.csv]" [CONFIRM=import]'
    abort usage if args[:report].blank?

    puts ShootingRecords::TaskRunner.import(args[:report], write: ENV['CONFIRM'] == 'import')
  end

  desc 'Read-only: list the cases one import run created, and which gained later work'
  task :rollback_plan, %i[run_id] => :environment do |_task, args|
    abort 'Usage: rake "shooting_records:rollback_plan[RUN_ID]"' if args[:run_id].blank?

    puts ShootingRecords::TaskRunner.rollback_plan(args[:run_id])
  end

  desc 'Read-only: list every import run and how many cases it created'
  task runs: :environment do
    puts ShootingRecords::TaskRunner.runs
  end
end
