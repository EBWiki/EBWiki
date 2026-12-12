# frozen_string_literal: true

require 'rails_helper'
require 'json'
require 'tmpdir'
require 'data_counts'

RSpec.describe DataCounts::Comparison do
  def snapshot(counts)
    { 'generated_at' => '2026-11-30T12:00:00Z', 'database' => 'db', 'counts' => counts }
  end

  let(:rails) { snapshot('cases' => 4036, 'users' => 120, 'versions' => 9000) }

  it 'matches when every count is equal' do
    comparison = described_class.new(rails, snapshot(rails['counts'].dup))
    expect(comparison).to be_match
    expect(comparison.rows.map(&:difference)).to all(eq(0))
  end

  it 'reports a count that differs, with the difference' do
    comparison = described_class.new(rails, snapshot('cases' => 4030, 'users' => 120,
                                                     'versions' => 9000))
    expect(comparison).not_to be_match
    row = comparison.rows.find { |r| r.metric == 'cases' }
    expect(row).not_to be_match
    expect(row.difference).to eq(-6)
  end

  it 'treats a metric missing on one side as a mismatch' do
    comparison = described_class.new(rails, snapshot('cases' => 4036, 'users' => 120))
    row = comparison.rows.find { |r| r.metric == 'versions' }
    expect(row.right).to be_nil
    expect(row).not_to be_match
    expect(row.difference).to be_nil
    expect(comparison).not_to be_match
  end

  it 'treats a metric only on the right as a mismatch' do
    comparison = described_class.new(snapshot('cases' => 1), snapshot('cases' => 1, 'users' => 2))
    expect(comparison.rows.map(&:metric)).to eq(%w[cases users])
    expect(comparison).not_to be_match
  end

  it 'prints one line per metric, marking mismatches' do
    report = described_class.new(rails, snapshot('cases' => 4030, 'users' => 120,
                                                 'versions' => 9000)).report
    expect(report.lines.size).to eq(4)
    expect(report).to match(/^MISMATCH\s+cases\s+4036\s+4030$/)
    expect(report).to match(/^ok\s+users\s+120\s+120$/)
  end

  it 'reads both snapshots from JSON files' do
    Dir.mktmpdir do |dir|
      left = File.join(dir, 'left.json')
      right = File.join(dir, 'right.json')
      File.write(left, JSON.generate(rails))
      File.write(right, JSON.generate(rails))
      expect(described_class.from_files(left, right)).to be_match
    end
  end

  it 'refuses a file without counts' do
    expect { described_class.new({}, rails) }.to raise_error(KeyError)
  end
end
