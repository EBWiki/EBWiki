# frozen_string_literal: true

require 'rails_helper'
require 'shooting_records'

RSpec.describe ShootingRecords::RollbackPlan, versioning: true do
  let!(:ohio) { create(:state_ohio) }
  let(:columns) { ShootingRecords::Comparison::REPORT_COLUMNS.join(',') }

  before do
    Geocoder::Lookup::Test.set_default_stub([{ 'latitude' => 39.76, 'longitude' => -84.19 }])
    PaperTrail.request.whodunnit = nil
  end

  after { Geocoder::Lookup::Test.set_default_stub(nil) }

  def import(run_id, *names)
    rows = names.map { |n| "#{n},2024-01-01,Dayton,OH,,https://e.org/#{n.tr(' ', '-')},S,missing,,x,import" }
    ShootingRecords::Importer.new("#{columns}\n#{rows.join("\n")}", write: true,
                                                                   today: Date.new(2026, 12, 12),
                                                                   run_id: run_id).call
  end

  it 'lists only this run, and separates cases that gained comments or edits' do
    import('run-a', 'Cat Doe', 'Dan Eve', 'Ed Fox')
    import('run-b', 'Flo Gee')
    commented = Case.find_by!(title: 'Dan Eve')
    create(:comment, commentable: commented)
    edited = Case.find_by!(title: 'Ed Fox')
    edited.update!(overview: 'A volunteer added detail.', summary: 'Added detail')

    plan = described_class.new('run-a')
    expect(plan.entries.map(&:title)).to contain_exactly('Cat Doe', 'Dan Eve', 'Ed Fox')
    expect(plan.untouched.map(&:title)).to eq(['Cat Doe'])
    expect(plan.touched.map { |e| [e.title, e.comments, e.edits] })
      .to contain_exactly(['Dan Eve', 1, 0], ['Ed Fox', 0, 1])
  end

  it 'ignores a case a signed-in user created with the same summary' do
    PaperTrail.request.whodunnit = '42'
    create(:case, title: 'Gail Ho', state: ohio,
                  summary: ShootingRecords::Importer.summary_for('run-a'))
    PaperTrail.request.whodunnit = nil
    expect(described_class.new('run-a').entries).to be_empty
  end
end
