# frozen_string_literal: true

require 'rails_helper'
require 'shooting_records'

RSpec.describe ShootingRecords::Comparison do
  let!(:ohio) { create(:state_ohio) }
  let!(:texas) { create(:state_texas) }
  let(:today) { Date.new(2026, 12, 12) }
  let(:header) { "name,date,city,state,age,source_url,source_title\n" }

  before { Geocoder::Lookup::Test.set_default_stub([{ 'latitude' => 39.76, 'longitude' => -84.19 }]) }
  after { Geocoder::Lookup::Test.set_default_stub(nil) }

  def case_for(name, date:, state: ohio, city: 'Dayton', title: nil)
    kase = create(:case, title: title || "#{name} case", date: date, state: state, city: city)
    create(:subject, name: name, case: kase)
    kase
  end

  def statuses(lines)
    described_class.new(header + lines.join("\n"), today: today).rows
                   .to_h { |row| [row['name'], [row['status'], row['case_ids'], row['reason']]] }
  end

  it 'sorts rows into existing, ambiguous, invalid and missing' do
    found = case_for('Ada Lane', date: Date.new(2021, 3, 2))
    moved = case_for('Bo Reed', date: Date.new(2022, 1, 1), state: texas)
    result = statuses(['ADA LANE Jr,2021-03-04,Dayton,OH,31,https://e.org/a,A',
                       'Bo Reed,2022-01-01,Dayton,OH,,https://e.org/b,B',
                       'Cy Moss,2019-05-05,Dayton,OH,,https://e.org/c,C',
                       'Di Park,2023-07-07,Toledo,OH,40,https://e.org/d,D'])
    expect(result['ADA LANE Jr']).to eq(['existing', found.id.to_s, 'name, date and state match'])
    expect(result['Bo Reed'].first(2)).to eq(['ambiguous', moved.id.to_s])
    expect(result['Cy Moss'].first).to eq('invalid')
    expect(result['Di Park'].first).to eq('missing')
  end

  it 'finds a name in a case title when no subject carries it' do
    kase = create(:case, title: 'Shooting of Eve Hart', date: Date.new(2024, 2, 2), state: ohio)
    result = statuses(['Eve Hart,2024-02-03,Dayton,OH,,https://e.org/e,E'])
    expect(result['Eve Hart'].first(2)).to eq(['existing', kase.id.to_s])
  end

  it 'marks a title match as ambiguous when the case subjects name someone else' do
    kase = case_for('John Smith Jones', date: Date.new(2024, 3, 3), title: 'John Smith Jones')
    result = statuses(['John Smith,2024-03-04,Toledo,OH,,https://e.org/js,JS'])
    expect(result['John Smith']).to eq(['ambiguous', kase.id.to_s,
                                        "the case title names this person but its subjects don't"])
  end

  it 'still checks the title when the case has a subject with a different name' do
    kase = case_for('Unknown man', date: Date.new(2024, 4, 4), title: 'Shooting of Kay Lin')
    result = statuses(['Kay Lin,2024-04-04,Dayton,OH,,https://e.org/kl,KL'])
    expect(result['Kay Lin'].first(2)).to eq(['ambiguous', kase.id.to_s])
  end

  it 'reports a match on a case dated before 2020 as ambiguous, not existing' do
    kase = case_for('Lee Ma', date: Date.new(2019, 12, 30))
    result = statuses(['Lee Ma,2020-01-02,Dayton,OH,,https://e.org/lm,LM'])
    expect(result['Lee Ma']).to eq(['ambiguous', kase.id.to_s,
                                    'the matching case is dated before 2020-01-01'])
  end

  it 'counts a match on a case dated from 2020 as existing' do
    kase = case_for('Mo Ny', date: Date.new(2020, 1, 1))
    result = statuses(['Mo Ny,2020-01-03,Dayton,OH,,https://e.org/mn,MN'])
    expect(result['Mo Ny'].first(2)).to eq(['existing', kase.id.to_s])
  end

  it 'does not treat two different names in another script as repeats' do
    rows = described_class.new(header + "王小明,2024-01-01,Dayton,OH,,https://e.org/w,W\n" \
                                        '李华,2024-01-01,Austin,TX,,https://e.org/l,L',
                               today: today).rows
    expect(rows.map { |row| row['status'] }).to eq(%w[missing missing])
  end

  it 'flags a different name on the same date and place as ambiguous' do
    kase = case_for('Fay Cole', date: Date.new(2024, 5, 5))
    result = statuses(['Faye Coal,2024-05-05,dayton,OH,,https://e.org/f,F'])
    expect(result['Faye Coal']).to eq(['ambiguous', kase.id.to_s,
                                       'same date and place, different name'])
  end

  it 'marks two matching cases as ambiguous instead of picking one' do
    first = case_for('Gus Hill', date: Date.new(2024, 6, 1))
    second = case_for('Gus Hill', date: Date.new(2024, 6, 3))
    result = statuses(['Gus Hill,2024-06-02,Dayton,OH,,https://e.org/g,G'])
    expect(result['Gus Hill'].first(2)).to eq(['ambiguous', "#{first.id} #{second.id}"])
  end

  it 'marks a repeated row as invalid so it is never imported twice' do
    rows = described_class.new(header + "Ivy Fox,2024-01-01,Dayton,OH,,https://e.org/i,I\n" \
                                        'Ivy Fox,2024-01-01,Dayton,OH,,https://e.org/j,J',
                               today: today).rows
    expect(rows.map { |row| row['status'] }).to eq(%w[missing invalid])
  end

  it 'writes nothing to the database' do
    expect { statuses(['Jo Kim,2024-01-01,Dayton,OH,,https://e.org/k,K']) }
      .not_to(change { [Case.count, Subject.count, Link.count] })
  end

  it 'writes a report with an empty review column and counts each status' do
    comparison = described_class.new(header + 'Kai Lu,2024-01-01,Dayton,OH,,https://e.org/l,L',
                                     today: today)
    report = CSV.parse(comparison.to_csv, headers: true)
    expect(report.headers).to eq(described_class::REPORT_COLUMNS)
    expect(report.first['review']).to eq('')
    expect(comparison.counts).to eq('missing' => 1)
  end

  it 'writes formula-like cells as text so a spreadsheet will not run them' do
    comparison = described_class.new(header + 'Lia Ma,2024-01-01,Dayton,OH,,https://e.org/q,=cmd()',
                                     today: today)
    report = CSV.parse(comparison.to_csv, headers: true)
    expect(report.first['source_title']).to eq("'=cmd()")
    expect(report.first['status']).to eq('invalid')
  end
end
