# frozen_string_literal: true

describe 'friendly_photos:export_cases' do
  include_context 'rake'

  before { allow(FriendlyPhotoCaseExport).to receive(:call).and_return(0) }

  around do |example|
    saved = ENV.delete('EXPORT_SOURCE')
    example.run
  ensure
    saved ? ENV['EXPORT_SOURCE'] = saved : ENV.delete('EXPORT_SOURCE')
  end

  it 'labels the export "database" by default' do
    subject.invoke
    expect(FriendlyPhotoCaseExport).to have_received(:call).with(source: 'database')
  end

  it 'uses the source given as an argument' do
    subject.invoke('staging')
    expect(FriendlyPhotoCaseExport).to have_received(:call).with(source: 'staging')
  end

  it 'falls back to EXPORT_SOURCE' do
    ENV['EXPORT_SOURCE'] = 'review'
    subject.invoke
    expect(FriendlyPhotoCaseExport).to have_received(:call).with(source: 'review')
  end
end
