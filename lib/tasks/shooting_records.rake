# frozen_string_literal: true

require 'shooting_records'

namespace :shooting_records do
  desc 'Read-only: compare a shooting records CSV with EBWiki and write a report CSV'
  task :compare, %i[input report] => :environment do |_task, args|
    abort 'Usage: rake "shooting_records:compare[input.csv,report.csv]"' if args[:report].blank?

    comparison = ShootingRecords::Comparison.new(File.read(args[:input]))
    File.write(args[:report], comparison.to_csv)
    puts "Wrote #{comparison.rows.size} rows to #{args[:report]}"
    comparison.counts.sort.each { |status, count| puts "  #{status}: #{count}" }
  end

  desc 'Create cases for report rows marked "import". Dry run unless CONFIRM=import'
  task :import, %i[report] => :environment do |_task, args|
    usage = 'Usage: rake "shooting_records:import[report.csv]" [CONFIRM=import]'
    abort usage if args[:report].blank?

    write = ENV['CONFIRM'] == 'import'
    importer = ShootingRecords::Importer.new(File.read(args[:report]), write: write)
    outcomes = importer.call
    dry_run = 'Dry run: nothing was saved. Add CONFIRM=import to write.'
    puts write ? "Import committed. Run #{importer.run_id}." : dry_run
    outcomes.each { |o| puts "  line #{o.line} #{o.name}: #{o.action} (#{o.detail})" }
    puts "  total: #{outcomes.map(&:action).tally}"
    next unless write

    log = "#{args[:report]}.run-#{importer.run_id}.created.txt"
    File.write(log, outcomes.filter_map(&:case_id).join("\n") + "\n")
    puts "Created case IDs written to #{log}"
  end

  desc 'Read-only: list the cases one import run created, and which gained later work'
  task :rollback_plan, %i[run_id] => :environment do |_task, args|
    abort 'Usage: rake "shooting_records:rollback_plan[RUN_ID]"' if args[:run_id].blank?

    plan = ShootingRecords::RollbackPlan.new(args[:run_id])
    puts "Run #{args[:run_id]}: #{plan.entries.size} cases. Nothing is deleted by this task."
    untouched = plan.untouched.map(&:case_id)
    puts "Untouched since import (#{untouched.size}): #{untouched.join(' ')}"
    plan.touched.each do |e|
      puts "  NEEDS A DECISION case #{e.case_id} #{e.title}: " \
           "#{e.edits} edits, #{e.comments} comments, #{e.follows} followers"
    end
  end
end
