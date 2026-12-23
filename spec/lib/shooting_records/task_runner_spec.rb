# frozen_string_literal: true

require 'rails_helper'
require 'shooting_records'

RSpec.describe ShootingRecords::TaskRunner do
  let!(:ohio) { create(:state_ohio) }
  let(:dir) { Pathname.new(Dir.mktmpdir) }
  let(:report) { dir.join('report.csv') }

  before do
    Geocoder::Lookup::Test.set_default_stub([{ 'latitude' => 39.76, 'longitude' => -84.19 }])
    report.write("#{ShootingRecords::Comparison::REPORT_COLUMNS.join(',')}\n" \
                 "Ray Su,2024-01-01,Dayton,OH,,https://e.org/r,S,missing,,x,import\n")
  end

  after do
    Geocoder::Lookup::Test.set_default_stub(nil)
    FileUtils.remove_entry(dir)
  end

  it 'still reports the committed run and case IDs when the run file cannot be written' do
    allow(File).to receive(:write).and_call_original
    allow(File).to receive(:write).with(/\.created\.txt\z/, anything).and_raise(Errno::EACCES)

    lines = described_class.import(report.to_s, write: true)
    kase = Case.find_by!(title: 'Ray Su')
    expect(lines.first).to match(/\AImport committed\. Run \S+\.\z/)
    expect(lines).to include("Created case IDs: #{kase.id}")
    expect(lines.last).to start_with('WARNING: the import is committed')
  end
end
