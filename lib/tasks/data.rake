# frozen_string_literal: true

require 'data_counts'

namespace :data do
  desc 'Print read-only row counts as JSON (OUT=path also writes them to a file)'
  task counts: :environment do
    json = DataCounts::Snapshot.new(connection: ActiveRecord::Base.connection).to_json
    File.write(ENV.fetch('OUT'), "#{json}\n") if ENV['OUT'].present?
    puts json
  end

  desc 'Compare two count files: LEFT=rails.json RIGHT=copy.json (exits 1 on a mismatch)'
  task compare: :environment do
    left = ENV.fetch('LEFT') { abort 'LEFT=<path to counts JSON> is required' }
    right = ENV.fetch('RIGHT') { abort 'RIGHT=<path to counts JSON> is required' }
    comparison = DataCounts::Comparison.from_files(left, right)
    puts comparison.report
    abort 'Counts differ.' unless comparison.match?
    puts 'All counts match.'
  end
end
