# frozen_string_literal: true

require 'shooting_records'

# Each task only checks its arguments and prints what ShootingRecords::TaskRunner returns.
namespace :shooting_records do
  runner = ShootingRecords::TaskRunner
  need = lambda do |args, *keys, usage|
    abort "Usage: rake \"shooting_records:#{usage}\"" if keys.any? { |key| args[key].blank? }
  end

  desc 'Read-only: compare a shooting records CSV with EBWiki and write a report CSV'
  task :compare, %i[input report] => :environment do |_task, args|
    need.call(args, :input, :report, 'compare[input.csv,report.csv]')
    puts runner.compare(args[:input], args[:report])
  end

  desc 'Create cases for report rows marked "import". Dry run unless CONFIRM=import'
  task :import, %i[report] => :environment do |_task, args|
    need.call(args, :report, 'import[report.csv]')
    puts runner.import(args[:report], write: ENV['CONFIRM'] == 'import')
  end

  desc 'Read-only: list the cases one import run created, and which gained later work'
  task :rollback_plan, %i[run_id] => :environment do |_task, args|
    need.call(args, :run_id, 'rollback_plan[RUN_ID]')
    puts runner.rollback_plan(args[:run_id])
  end

  desc 'Delete a run\'s untouched cases listed in its run file. Dry run unless CONFIRM=delete'
  task :delete_untouched, %i[run_id run_file] => :environment do |_task, args|
    need.call(args, :run_id, :run_file, 'delete_untouched[RUN_ID,run_file]')
    puts runner.delete_untouched(args[:run_id], args[:run_file], write: ENV['CONFIRM'] == 'delete')
  end

  desc 'Read-only: list every import run and how many cases it created'
  task(runs: :environment) { puts runner.runs }
end
