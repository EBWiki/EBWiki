# frozen_string_literal: true

require 'rails_helper'
require 'shooting_records'

RSpec.describe ShootingRecords::Importer do
  let!(:ohio) { create(:state_ohio) }
  let(:today) { Date.new(2026, 12, 12) }
  let(:columns) { ShootingRecords::Comparison::REPORT_COLUMNS.join(',') }

  before { Geocoder::Lookup::Test.set_default_stub([{ 'latitude' => 39.76, 'longitude' => -84.19 }]) }
  after { Geocoder::Lookup::Test.set_default_stub(nil) }

  def report(*rows)
    "#{columns}\n#{rows.join("\n")}"
  end

  def row(name, review: 'import', date: '2024-01-01', url: 'https://e.org/x', status: 'missing')
    "#{name},#{date},Dayton,OH,29,#{url},News story,#{status},,no case,#{review}"
  end

  def import(text, write: true)
    described_class.new(text, write: write, today: today, run_id: 'run-1').call
  end

  it 'creates the case, subject and source link for an approved missing row', versioning: true do
    outcomes = import(report(row('Ann Bell')))
    kase = Case.find_by!(title: 'Ann Bell')
    expect(outcomes.map(&:action)).to eq(['created'])
    expect(kase).to have_attributes(date: Date.new(2024, 1, 1), city: 'Dayton', state: ohio,
                                    cause_of_death: 'shooting')
    expect(kase.subjects.map { |s| [s.name, s.age] }).to eq([['Ann Bell', 29]])
    expect(kase.links.map { |l| [l.url, l.title] }).to eq([['https://e.org/x', 'News story']])
    expect(kase.versions.last.comment).to eq(described_class.summary_for('run-1'))
    expect(outcomes.first.case_id).to eq(kase.id)
  end

  it 'keeps the blurb under the limit and the full source address in the overview' do
    url = "https://example.org/#{'a' * 460}"
    import(report(row('Amy Bo', url: url)))
    kase = Case.find_by!(title: 'Amy Bo')
    expect(kase.blurb.length).to be <= Case::MAX_BLURB_CHARACTERS
    expect(kase.overview).to include(url)
  end

  it 'skips a row marked import whose report status is not missing' do
    outcomes = nil
    expect { outcomes = import(report(row('Bea Cy', status: 'invalid'))) }
      .not_to(change(Case, :count))
    expect(outcomes.first.detail).to include('report status is "invalid"')
  end

  it 'ignores rows that were not marked import' do
    expect { import(report(row('Ben Cho', review: ''), row('Cal Dee', review: 'skip'))) }
      .not_to(change(Case, :count))
  end

  it 'saves nothing on a dry run but reports what it would create' do
    outcomes = nil
    expect { outcomes = import(report(row('Dot Eng')), write: false) }
      .not_to(change { [Case.count, Subject.count, Link.count] })
    expect(outcomes.map(&:action)).to eq(['would create'])
  end

  it 'skips a row whose case exists now and never changes that case' do
    kase = create(:case, title: 'Eli Fry', date: Date.new(2024, 1, 2), state: ohio, city: 'Dayton')
    expect { @outcomes = import(report(row('Eli Fry'))) }.not_to(change { kase.reload.attributes })
    expect(@outcomes.map(&:action)).to eq(['skipped'])
    expect(Case.where(title: 'Eli Fry').count).to eq(1)
  end

  it 'creates nothing new when the same report is run twice' do
    text = report(row('Fin Gray'), row('Gil Hu', date: '2024-02-02'))
    import(text)
    expect { import(text) }.not_to(change { [Case.count, Subject.count, Link.count] })
    expect(import(text).map(&:action)).to eq(%w[skipped skipped])
  end

  it 'creates one case when the same person is approved twice in one report' do
    expect { import(report(row('Hal Ito'), row('Hal Ito', url: 'https://e.org/y'))) }
      .to change(Case, :count).by(1)
  end

  it 'skips an approved row that is invalid, such as a date before 2020' do
    outcomes = import(report(row('Ida Jun', date: '2019-12-31')))
    expect(outcomes.first.action).to eq('skipped')
    expect(outcomes.first.detail).to include('before 2020-01-01')
  end

  it 'rolls back every row when one row fails to save' do
    allow(ShootingRecords::CaseBuilder).to receive(:new).and_call_original
    allow(ShootingRecords::CaseBuilder).to receive(:new)
      .with(having_attributes(name: 'Kit Lo'), summary: anything)
      .and_raise(ActiveRecord::RecordInvalid)
    expect { import(report(row('Jay Ko'), row('Kit Lo', date: '2024-03-03'))) }
      .to raise_error(ActiveRecord::RecordInvalid)
    expect(Case.where(title: %w[Jay\ Ko Kit\ Lo])).to be_empty
  end

  it 'gives each run its own ID, even within the same second' do
    ids = Array.new(2) { described_class.new("#{columns}\n", today: today).run_id }
    expect(ids).to all(match(/\A\d{8}T\d{6}Z-\h{8}\z/))
    expect(ids.uniq.size).to eq(2)
  end
end
