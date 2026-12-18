# frozen_string_literal: true

require 'rails_helper'
require 'shooting_records'

RSpec.describe ShootingRecords::Record do
  let!(:state) { create(:state_ohio) }
  let(:today) { Date.new(2026, 12, 12) }
  let(:row) do
    { 'name' => 'Ada Lane', 'date' => '2021-03-04', 'city' => 'Dayton', 'state' => 'oh',
      'age' => '31', 'source_url' => 'https://example.org/story', 'source_title' => 'Story' }
  end

  def record(overrides = {})
    described_class.new(row.merge(overrides), line: 2, today: today)
  end

  it 'accepts a complete row and finds the state from a lower-case code' do
    expect(record).to be_valid
    expect(record.state).to eq(state)
  end

  it 'accepts the first and last days of the window' do
    expect(record('date' => '2020-01-01')).to be_valid
    expect(record('date' => '2026-12-12')).to be_valid
  end

  {
    { 'date' => '2019-12-31' } => 'before 2020-01-01',
    { 'date' => '2026-12-13' } => 'in the future',
    { 'date' => '03/04/2021' } => 'not YYYY-MM-DD',
    { 'state' => 'ZZ' } => 'not a known two-letter code',
    { 'name' => ' ' } => 'name is blank',
    { 'city' => '' } => 'city is blank',
    { 'source_url' => '' } => 'source_url is blank',
    { 'source_url' => 'javascript:alert(1)' } => 'not an http(s) address',
    { 'age' => 'thirty' } => 'not a whole number',
    { 'date' => '2' * 129 } => 'not YYYY-MM-DD',
    { 'source_url' => 'https://example.org:bad/x' } => 'not an http(s) address',
    { 'source_url' => 'ftp://example.org/file' } => 'not an http(s) address',
    { 'source_url' => 'https://localhost/x' } => 'not an http(s) address',
    { 'name' => '=HYPERLINK("https://e.org")' } => 'spreadsheet formula character',
    { 'source_title' => '@SUM(1)' } => 'spreadsheet formula character',
    { 'city' => '+1' } => 'spreadsheet formula character',
    { 'name' => '???' } => 'name has no letters or digits'
  }.each do |change, message|
    it "rejects #{change.inspect}" do
      expect(record(change).errors.join).to include(message)
    end
  end
end
