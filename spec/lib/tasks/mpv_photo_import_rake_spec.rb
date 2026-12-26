# frozen_string_literal: true

require 'rails_helper'

describe 'mpv_photo_import:run' do
  let(:rake) { Rake::Application.new }
  let(:report) { MpvPhotoImport::Report.new }

  before do
    Rake.application = rake
    Rake::Task.define_task(:environment)
    load Rails.root.join('lib/tasks/mpv_photo_import.rake')
    importer = instance_double(MpvPhotoImport::Importer, call: report)
    allow(MpvPhotoImport::Importer).to receive(:new).and_return(importer)
  end

  around do |example|
    original = ENV.fetch('CSV_PATH', nil)
    ENV['CSV_PATH'] = '/tmp/mpv.csv'
    example.run
  ensure
    ENV['CSV_PATH'] = original
  end

  it 'refuses to run in production' do
    allow(Rails.env).to receive(:production?).and_return(true)

    expect { rake['mpv_photo_import:run'].invoke }
      .to raise_error(SystemExit, /staging only/)
    expect(MpvPhotoImport::Importer).not_to have_received(:new)
  end

  it 'prints the counts and succeeds when no row failed' do
    expect { rake['mpv_photo_import:run'].invoke }.to output(/"error_count":0/).to_stdout
  end

  it 'exits non-zero when a row failed' do
    report.record_error('line 3: RuntimeError: boom')

    expect { rake['mpv_photo_import:run'].invoke }
      .to output(/"error_count":1/).to_stdout
      .and raise_error(SystemExit, /line 3/)
  end
end
