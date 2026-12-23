# frozen_string_literal: true

require 'rails_helper'

describe 'shooting_records', versioning: true do
  let!(:ohio) { create(:state_ohio) }
  let(:dir) { Pathname.new(Dir.mktmpdir) }
  let(:input) { dir.join('input.csv') }
  let(:report) { dir.join('report.csv') }
  let(:rake) { Rake::Application.new }

  before do
    Geocoder::Lookup::Test.set_default_stub([{ 'latitude' => 39.76, 'longitude' => -84.19 }])
    PaperTrail.request.whodunnit = nil
    Rake.application = rake
    Rake.application.rake_require('lib/tasks/shooting_records', [Rails.root.to_s], [])
    Rake::Task.define_task(:environment)
    input.write("name,date,city,state,age,source_url,source_title\n" \
                "Lee Moe,#{Date.current.prev_day.iso8601},Dayton,OH,22,https://e.org/m,Story\n")
  end

  after do
    ENV.delete('CONFIRM')
    Geocoder::Lookup::Test.set_default_stub(nil)
    FileUtils.remove_entry(dir)
  end

  it 'compares, then imports only after review and CONFIRM=import' do
    expect { rake['shooting_records:compare'].invoke(input.to_s, report.to_s) }
      .to output(/missing: 1/).to_stdout
    reviewed = CSV.parse(report.read, headers: true).each { |r| r['review'] = 'import' }
    report.write(reviewed.to_csv)

    expect { rake['shooting_records:import'].invoke(report.to_s) }
      .to output(/Dry run/).to_stdout
    expect(Case.where(title: 'Lee Moe')).to be_empty

    rake['shooting_records:import'].reenable
    ENV['CONFIRM'] = 'import'
    expect { rake['shooting_records:import'].invoke(report.to_s) }.to output(/created/).to_stdout
    expect(Case.where(title: 'Lee Moe').count).to eq(1)

    log = Dir[dir.join('report.csv.run-*.created.txt')].first
    expect(File.read(log).split).to eq([Case.find_by!(title: 'Lee Moe').id.to_s])
    run_id = log[/run-(.+)\.created\.txt/, 1]
    expect { rake['shooting_records:rollback_plan'].invoke(run_id) }
      .to output(/Untouched since import \(1\)/).to_stdout
  end
end
