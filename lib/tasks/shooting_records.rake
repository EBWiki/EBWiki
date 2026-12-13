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
    outcomes = ShootingRecords::Importer.new(File.read(args[:report]), write: write).call
    puts write ? 'Import committed.' : 'Dry run: nothing was saved. Add CONFIRM=import to write.'
    outcomes.each { |o| puts "  line #{o.line} #{o.name}: #{o.action} (#{o.detail})" }
    puts "  total: #{outcomes.map(&:action).tally}"
  end
end
