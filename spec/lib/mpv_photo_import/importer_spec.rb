# frozen_string_literal: true

require 'rails_helper'

RSpec.describe MpvPhotoImport::Importer do
  include RailsEnvHelper

  let(:csv_path) { Rails.root.join('spec/fixtures/files/mpv_import_sample.csv') }
  let(:california) { create(:state, name: 'California', ansi_code: 'CA') }
  let(:texas) { create(:state, name: 'Texas', ansi_code: 'TX') }
  let(:ohio) { create(:state, name: 'Ohio', ansi_code: 'OH') }
  let(:new_york) { create(:state, name: 'New York', ansi_code: 'NY') }
  let(:louisiana) { create(:state, name: 'Louisiana', ansi_code: 'LA') }

  before do
    allow_any_instance_of(Case).to receive(:geocode).and_return(true)

    create(:case, title: 'Maria Lopez', date: Date.new(2020, 5, 15), state: california)
    create(:case, title: 'John Smith', date: Date.new(2020, 6, 1), state: texas)
    create(:case, title: 'Alice Exact', date: Date.new(2020, 8, 10), state: ohio)
    create(:case, title: 'Eve Second Exact', date: Date.new(2020, 12, 1), state: louisiana)
    create(:case, title: 'Kelly Exact', date: Date.new(2021, 3, 10), state: create(:state, name: 'Florida', ansi_code: 'FL'))
    create(:case, title: 'Nina Auto Two', date: Date.new(2021, 6, 18), state: california)
    create(:case, title: 'Paula Review Date', date: Date.new(2021, 8, 23), state: new_york)
    stub_rails_env('staging')
  end

  %w[production development test review].each do |environment|
    it "refuses a direct call in #{environment} before reading the CSV" do
      # A missing file would raise Errno::ENOENT if the CSV were opened first.
      missing_csv = Rails.root.join('tmp/mpv_import_missing.csv')
      stub_rails_env(environment)
      message = 'MPV photo import runs on staging only'
      message += " (current environment: #{environment})" unless environment == 'production'
      error_class = if environment == 'production'
                      RuntimeError
                    else
                      MpvPhotoImport::EnvironmentGuard::EnvironmentNotAllowedError
                    end
      importer = described_class.new(csv_path: missing_csv)

      expect { importer.call }
        .to raise_error(error_class, message) { |error| expect(error.class).to eq(error_class) }
      expect(Case.where.not(photo_url: nil)).not_to exist
      expect(CaseMpvPhotoReview.count).to eq(0)
    end
  end

  it 'checks Rails.env when call runs, not when the importer is built' do
    importer = described_class.new(csv_path: csv_path)
    stub_rails_env('production')

    expect { importer.call }
      .to raise_error(RuntimeError, 'MPV photo import runs on staging only')
    expect(Case.where.not(photo_url: nil)).not_to exist
  end

  it 'does not accept an environment from the caller' do
    expect { described_class.new(csv_path: csv_path, environment: 'staging') }
      .to raise_error(ArgumentError, /unknown keyword: :environment/)
  end

  it 'imports the fixture with auto matches, review rows, and mugshot rejections' do
    report = described_class.new(csv_path: csv_path).call
    expect(report.errors).to eq([])

    maria = Case.find_by(title: 'Maria Lopez')
    expect(maria.photo_url).to eq('https://example.com/photos/maria-lopez.jpg')
    expect(maria.photo_status).to eq('shown')
    expect(maria.photo_credit).to eq('Mapping Police Violence')

    expect(CaseMpvPhotoReview.find_by(mpv_name: 'Jon Smith')).to be_present

    expect(report.to_h).to eq(auto_matched: 5, review_queue: 2, rejected: 3,
                              skipped: 12, kept: 0, error_count: 0)
  end

  it 'changes nothing when the same file is imported twice' do
    first = described_class.new(csv_path: csv_path).call
    photos = Case.order(:id).pluck(:photo_url, :photo_status)
    review_count = CaseMpvPhotoReview.count

    second = described_class.new(csv_path: csv_path).call

    expect(Case.order(:id).pluck(:photo_url, :photo_status)).to eq(photos)
    expect(CaseMpvPhotoReview.count).to eq(review_count)
    expect(second.to_h).to include(auto_matched: 0, review_queue: 0, error_count: 0,
                                   kept: first.auto_matched + first.review_queue)
  end

  it 'does not auto-accept when only the name is slightly off' do
    described_class.new(csv_path: csv_path).call

    john_case = Case.find_by(title: 'John Smith')
    expect(john_case.photo_url).to be_nil
  end
end
