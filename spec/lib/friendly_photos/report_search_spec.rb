# frozen_string_literal: true

require 'rails_helper'
require_relative 'people_report_helpers'

RSpec.describe FriendlyPhotos::ReportSearch do
  include PeopleReportHelpers

  it 'counts providers that failed and still returns what the others found' do
    http = PeopleReportHelpers::RoutedHttp.new { |_url, _params| raise FriendlyPhotos::RequestError, 'http_429' }
    reporter = FriendlyPhotos::ErrorReporter.new(logger: PeopleReportHelpers::ReportLogger.new)
    hits, failures, providers = described_class.new(http: http, reporter: reporter).call(person_for)
    expect(hits).to eq([])
    expect(failures).to eq(3)
    expect(providers).to eq(3)
  end

  it 'searches for the person by name and city' do
    queries = []
    http = PeopleReportHelpers::RoutedHttp.new do |_url, params|
      queries << (params[:gsrsearch] || params[:q] || params['q'])
      {}
    end
    reporter = FriendlyPhotos::ErrorReporter.new(logger: PeopleReportHelpers::ReportLogger.new)
    described_class.new(http: http, reporter: reporter).call(person_for)
    expect(queries.compact).to include('Jane Doe Albany')
  end
end
