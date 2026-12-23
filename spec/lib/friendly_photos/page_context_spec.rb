# frozen_string_literal: true

require 'rails_helper'
require_relative 'people_report_helpers'

RSpec.describe FriendlyPhotos::PageContext do
  let(:logger) { PeopleReportHelpers::ReportLogger.new }
  let(:reporter) { FriendlyPhotos::ErrorReporter.new(logger: logger) }

  it 'returns the opening text of an English Wikipedia article and caches it' do
    http = PeopleReportHelpers::RoutedHttp.new do |_url, params|
      expect(params[:titles]).to eq('Killing of Jane Doe')
      { 'query' => { 'pages' => { '1' => { 'extract' => 'Jane Doe was killed in Albany in 2019.' } } } }
    end
    context = described_class.new(http: http, reporter: reporter)
    2.times { expect(context.call('https://en.wikipedia.org/wiki/Killing_of_Jane_Doe')).to include('2019') }
    expect(http.calls.size).to eq(1)
  end

  it 'skips pages that are not English Wikipedia articles' do
    http = PeopleReportHelpers::RoutedHttp.new { raise 'no call expected' }
    expect(described_class.new(http: http, reporter: reporter).call('https://commons.wikimedia.org/wiki/File:x.jpg'))
      .to be_nil
  end

  it 'reports a failed lookup and returns nil' do
    http = PeopleReportHelpers::RoutedHttp.new { raise FriendlyPhotos::RequestError, 'http_500' }
    expect(described_class.new(http: http, reporter: reporter).call('https://en.wikipedia.org/wiki/X')).to be_nil
    expect(logger.lines.join).to include('friendly_photos_page_context_failed')
  end
end
