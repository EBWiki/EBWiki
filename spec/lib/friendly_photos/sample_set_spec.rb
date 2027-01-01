# frozen_string_literal: true

require 'rails_helper'

# Runs the friendly photo search over a named sample set of cases with recorded
# provider responses (no network, no keys), and checks each case ends with a
# photo that can be applied or with "none found", and that no booking or jail
# photo can ever be applied. Manifest: spec/fixtures/friendly_photos/sample_set.yml
RSpec.describe 'Friendly photo search over the GKT-175 sample set' do
  manifest = YAML.load_file(Rails.root.join('spec/fixtures/friendly_photos/sample_set.yml'))
  sample_cases = manifest.fetch('cases')

  # Answers the finder's HTTP calls from the manifest and records every call.
  recorded_http = Class.new do
    attr_reader :calls

    def initialize(cases)
      @cases = cases
      @calls = []
    end

    def get_json(url, params)
      @calls << { url: url, params: params }
      host = URI.parse(url).host
      return { 'query' => { 'pages' => {} } } if host == 'en.wikipedia.org'
      return commons_body(params[:gsrsearch]) if host == 'commons.wikimedia.org'

      openverse_body(params[:q])
    end

    def searched?(name)
      @calls.any? do |call|
        call[:params].values_at(:gsrsearch, :q).compact.any? { |query| query.include?(name) }
      end
    end

    # True when the provider at host was asked about name. Commons takes the
    # name in gsrsearch and Openverse in q.
    def searched_on?(host, name)
      key = { 'commons.wikimedia.org' => :gsrsearch, 'api.openverse.org' => :q }.fetch(host)
      @calls.any? do |call|
        URI.parse(call[:url]).host == host && call[:params][key].to_s.include?(name)
      end
    end

    private

    def hits_for(query, provider)
      row = @cases.find { |entry| query.to_s.include?(entry.fetch('name')) }
      Array(row&.fetch('hits')).select { |hit| hit.fetch('provider') == provider }
    end

    def commons_body(query)
      pages = hits_for(query, 'commons').each_with_index.to_h do |hit, index|
        [(index + 1).to_s, commons_page(hit, index + 1)]
      end
      { 'query' => { 'pages' => pages } }
    end

    def commons_page(hit, page_id)
      file = hit.fetch('file')
      {
        'pageid' => page_id,
        'title' => "File:#{file}",
        'imageinfo' => [{
          'url' => "https://upload.wikimedia.org/wikipedia/commons/a/ab/#{file}",
          'mime' => 'image/jpeg',
          'descriptionurl' => "https://commons.wikimedia.org/wiki/File:#{file}",
          'extmetadata' => {
            'LicenseShortName' => { 'value' => 'CC BY-SA 4.0' },
            'LicenseUrl' => { 'value' => 'https://creativecommons.org/licenses/by-sa/4.0/' },
            'ImageDescription' => { 'value' => hit.fetch('title') }
          }
        }]
      }
    end

    def openverse_body(query)
      results = hits_for(query, 'openverse').map do |hit|
        {
          'title' => hit.fetch('title'),
          'url' => "https://live.staticflickr.com/65535/#{hit.fetch('file')}",
          'foreign_landing_url' => "https://www.flickr.com/photos/sample/#{hit.fetch('file')}",
          'license' => 'by',
          'license_url' => 'https://creativecommons.org/licenses/by/2.0/',
          'creator' => 'Sample family'
        }
      end
      { 'results' => results }
    end
  end

  let(:http) { recorded_http.new(sample_cases) }
  let(:reporter) { FriendlyPhotos::ErrorReporter.new(logger: Logger.new(IO::NULL)) }

  def search(row)
    FriendlyPhotos::CandidateSearch.new(
      name: row.fetch('name'), city: row.fetch('city'), http: http, reporter: reporter
    ).call
  end

  def applies?(hit)
    FriendlyPhotos::ApplyCandidate.new.call(hit: hit).success
  end

  it 'has at least five named cases, with both outcomes and at least one booking photo' do
    expect(sample_cases.size).to be >= 5
    expect(sample_cases.map { |row| row.fetch('expect') }.uniq)
      .to contain_exactly('friendly', 'none_found')
    expect(sample_cases.flat_map { |row| row.fetch('hits') }.count { |hit| hit['mugshot'] })
      .to be >= 1
  end

  sample_cases.each do |row|
    context "when searching for #{row.fetch('name')} (#{row.fetch('expect')})" do
      let(:hits) { search(row) }

      it 'searches the providers for this case' do
        hits
        expect(http.searched?(row.fetch('name'))).to be(true)
      end

      it 'asks both Commons and Openverse about this case' do
        hits
        expect(http.searched_on?('commons.wikimedia.org', row.fetch('name'))).to be(true)
        expect(http.searched_on?('api.openverse.org', row.fetch('name'))).to be(true)
      end

      it 'ends with the expected outcome' do
        applyable = hits.select { |hit| applies?(hit) }

        if row.fetch('expect') == 'friendly'
          expect(applyable).not_to be_empty
          expect(applyable).to all(have_attributes(likely_mugshot: false))
        else
          expect(applyable).to be_empty
        end
      end

      it 'never applies a booking or jail photo' do
        booking_titles = row.fetch('hits').select { |hit| hit['mugshot'] }
        booking_titles = booking_titles.map { |hit| hit.fetch('title') }
        booking_hits = hits.select { |hit| booking_titles.include?(hit.description) }

        expect(booking_hits.size).to eq(booking_titles.size)
        booking_hits.each do |hit|
          outcome = FriendlyPhotos::ApplyCandidate.new.call(hit: hit)
          expect(outcome.success).to be(false)
          expect(outcome.error).to include('not a healthy profile picture')
        end
      end
    end
  end
end
