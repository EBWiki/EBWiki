# frozen_string_literal: true

require 'rails_helper'
require 'csv'
require 'tmpdir'
require_relative 'people_report_helpers'
require_relative '../../../lib/friendly_photos/image_report_cli'

# End to end: two exports in, one merged CSV and a summary out, with the web
# answered by a stub that returns a Commons photo for Jane Doe only.
RSpec.describe FriendlyPhotos::ImageReportCli do
  include PeopleReportHelpers

  let(:commons_answer) do
    {
      'query' => { 'pages' => { '1' => {
        'title' => 'File:Jane Doe Albany 2018.jpg',
        'imageinfo' => [{
          'url' => 'https://upload.wikimedia.org/wikipedia/commons/a/ab/Jane_Doe_Albany_2018.jpg', 'mime' => 'image/jpeg',
          'descriptionurl' => 'https://commons.wikimedia.org/wiki/File:Jane_Doe_Albany_2018.jpg',
          'extmetadata' => {
            'LicenseShortName' => { 'value' => 'CC BY 4.0' },
            'LicenseUrl' => { 'value' => 'https://creativecommons.org/licenses/by/4.0' },
            'Artist' => { 'value' => 'A. Photographer' },
            'ImageDescription' => { 'value' => 'Jane Doe in Albany, killed by police in 2019' }
          }
        }]
      } } }
    }
  end

  let(:http) do
    PeopleReportHelpers::RoutedHttp.new do |url, params|
      query = params[:gsrsearch] || params[:q] || params['q']
      if URI.parse(url).host == 'commons.wikimedia.org' && query.to_s.start_with?('Jane Doe')
        commons_answer
      else
        {}
      end
    end
  end

  def export(dir, name, records)
    path = File.join(dir, "#{name}.log")
    lines = records.map { |record| FriendlyPhotos::CaseExport.line(record) }
    File.write(path, "#{lines.join("\n")}\n#{FriendlyPhotos::CaseExport.done_line(records.size)}\n", encoding: Encoding::UTF_8)
    path
  end

  it 'merges both databases and writes the CSV and summary' do
    Dir.mktmpdir do |dir|
      staging = export(dir, 'staging', [case_record, case_record(case_id: 2, slug: 'john-roe', subject_names: ['John Roe'])])
      production = export(dir, 'production', [case_record(source: 'production', case_id: 7),
                                              case_record(source: 'production', case_id: 8, slug: 'amy-poe',
                                                          subject_names: ['Amy Poe'], avatar: 'amy.jpg')])
      out = StringIO.new
      code = described_class.call(
        ['--export', "staging=#{staging}", '--export', "production=#{production}",
         '--base-url', 'staging=https://staging.ebwiki.org', '--out', File.join(dir, 'r.csv'),
         '--summary', File.join(dir, 's.json'), '--workers', '2'],
        out: out, err: StringIO.new, http: http
      )
      expect(code).to eq(0)
      table = CSV.read(File.join(dir, 'r.csv'), headers: true)
      by_name = table.to_h { |row| [row['person_name'], row] }
      expect(by_name.keys).to contain_exactly('Jane Doe', 'John Roe', 'Amy Poe')
      expect(by_name['Jane Doe']['status']).to eq('found_free')
      expect(by_name['Jane Doe']['databases']).to eq('staging; production')
      expect(by_name['John Roe']['status']).to eq('not_found')
      expect(by_name['Amy Poe']['status']).to eq('has_image')
      summary = JSON.parse(File.read(File.join(dir, 's.json')))
      expect(summary).to include('people' => 3, 'has_image' => 1, 'found_free' => 1, 'not_found' => 1)
    end
  end

  it 'reads and writes non-ASCII names whatever the default encoding is' do
    previous = Encoding.default_external
    Dir.mktmpdir do |dir|
      Encoding.default_external = Encoding::US_ASCII
      path = export(dir, 'staging', [case_record(subject_names: ['José Núñez'], avatar: 'jose.jpg')])
      code = described_class.call(
        ['--export', "staging=#{path}", '--out', File.join(dir, 'r.csv'), '--workers', '1'],
        out: StringIO.new, err: StringIO.new, http: http
      )
      expect(code).to eq(0)
      table = CSV.read(File.join(dir, 'r.csv'), headers: true, encoding: 'UTF-8')
      expect(table.first['person_name']).to eq('José Núñez')
    ensure
      Encoding.default_external = previous
    end
  end

  it 'lists why searches failed in the summary' do
    failing = PeopleReportHelpers::RoutedHttp.new do |url, _params|
      raise FriendlyPhotos::RequestError, 'http_429' if URI.parse(url).host == 'en.wikipedia.org'

      {}
    end
    Dir.mktmpdir do |dir|
      path = export(dir, 'staging', [case_record(subject_names: ['John Roe'])])
      err = StringIO.new
      described_class.call(
        ['--export', "staging=#{path}", '--out', File.join(dir, 'r.csv'),
         '--summary', File.join(dir, 's.json'), '--workers', '1'],
        out: StringIO.new, err: err, http: failing
      )
      summary = JSON.parse(File.read(File.join(dir, 's.json')))
      expect(summary['search_failure_reasons']).to include('wikipedia http_429' => 1)
      expect(err.string).to include('search failed: wikipedia http_429 x1')
    end
  end

  it 'exits 2 without an export' do
    err = StringIO.new
    expect(described_class.call([], out: StringIO.new, err: err, http: http)).to eq(2)
    expect(err.string).to include('--export')
  end
end
