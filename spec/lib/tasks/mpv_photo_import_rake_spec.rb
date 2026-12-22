# frozen_string_literal: true

require 'rails_helper'

describe 'mpv_photo_import:run' do
  include RailsEnvHelper

  let(:rake) { Rake::Application.new }
  let(:report) { MpvPhotoImport::Report.new }
  let(:importer) { instance_double(MpvPhotoImport::Importer, call: report) }

  before do
    Rake.application = rake
    Rake::Task.define_task(:environment)
    load Rails.root.join('lib/tasks/mpv_photo_import.rake')
    allow(MpvPhotoImport::Importer).to receive(:new).and_return(importer)
    stub_rails_env('staging')
  end

  around do |example|
    original = ENV.fetch('CSV_PATH', nil)
    ENV['CSV_PATH'] = '/tmp/mpv.csv'
    example.run
  ensure
    ENV['CSV_PATH'] = original
  end

  %w[production development test review].each do |environment|
    it "refuses to run in #{environment} before reading CSV_PATH" do
      stub_rails_env(environment)
      message = 'MPV photo import runs on staging only'
      message += " (current environment: #{environment})" unless environment == 'production'
      ENV.delete('CSV_PATH')
      path_reads = []
      allow(ENV).to receive(:fetch).and_wrap_original do |original, *args, &block|
        path_reads << args.first if args.first == 'CSV_PATH'
        original.call(*args, &block)
      end
      allow(ENV).to receive(:[]).and_wrap_original do |original, key|
        path_reads << key if key == 'CSV_PATH'
        original.call(key)
      end

      expect { rake['mpv_photo_import:run'].invoke }
        .to raise_error(SystemExit, message)
      expect(path_reads).to be_empty
      expect(MpvPhotoImport::Importer).not_to have_received(:new)
    end
  end

  it 'runs the importer in staging with the CSV_PATH file' do
    expect { rake['mpv_photo_import:run'].invoke }.to output.to_stdout
    expect(MpvPhotoImport::Importer).to have_received(:new).with(csv_path: '/tmp/mpv.csv')
    expect(importer).to have_received(:call).once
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
