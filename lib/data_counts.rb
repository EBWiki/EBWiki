# frozen_string_literal: true

require 'json'
require 'time'

# Read-only row counts for comparing two copies of EBWiki's data, for
# example the Rails database and a Hanami copy taken from it.
#
# Snapshot runs SELECT statements only. Comparison takes two snapshots
# (as hashes, usually read back from JSON files) and reports each metric.
module DataCounts
  # Each metric is one SELECT COUNT(*) query. Keys are stable: they are
  # written to JSON and compared across databases.
  METRICS = {
    'cases' => 'SELECT COUNT(*) FROM cases',
    'users' => 'SELECT COUNT(*) FROM users',
    'confirmed_users' => 'SELECT COUNT(*) FROM users WHERE confirmed_at IS NOT NULL',
    'follows' => 'SELECT COUNT(*) FROM follows',
    'case_follows' => "SELECT COUNT(*) FROM follows WHERE followable_type = 'Case'",
    'versions' => 'SELECT COUNT(*) FROM versions',
    'case_versions' => "SELECT COUNT(*) FROM versions WHERE item_type = 'Case'"
  }.freeze

  # Counts every metric on one database connection.
  class Snapshot
    def initialize(connection:, metrics: METRICS, clock: Time)
      @connection = connection
      @metrics = metrics
      @clock = clock
    end

    def counts
      @metrics.transform_values { |sql| Integer(@connection.select_value(sql)) }
    end

    def to_h
      {
        'generated_at' => @clock.now.utc.iso8601,
        'database' => @connection.current_database,
        'counts' => counts
      }
    end

    def to_json(*)
      JSON.pretty_generate(to_h)
    end
  end

  # One metric compared across two snapshots.
  Row = Struct.new(:metric, :left, :right) do
    def match?
      !left.nil? && left == right
    end

    def difference
      return nil if left.nil? || right.nil?

      right - left
    end
  end

  # Compares the counts of two snapshot hashes, metric by metric.
  # A metric present on only one side is a mismatch.
  class Comparison
    def self.from_files(left_path, right_path)
      new(JSON.parse(File.read(left_path)), JSON.parse(File.read(right_path)))
    end

    def initialize(left, right)
      @left = left.fetch('counts')
      @right = right.fetch('counts')
    end

    def rows
      (@left.keys | @right.keys).map { |metric| Row.new(metric, @left[metric], @right[metric]) }
    end

    def match?
      rows.all?(&:match?)
    end

    def report
      lines = rows.map do |row|
        format('%<status>-8s %<metric>-16s %<left>10s %<right>10s',
               status: row.match? ? 'ok' : 'MISMATCH', metric: row.metric,
               left: row.left.inspect, right: row.right.inspect)
      end
      header = format('%<s>-8s %<m>-16s %<l>10s %<r>10s', s: 'status', m: 'metric', l: 'left',
                                                           r: 'right')
      ([header] + lines).join("\n")
    end
  end
end
