# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FriendlyPhotoReviewList do
  # Stands in for FriendlyPhotoFinder: no network, records each search.
  let(:finder) do
    Class.new do
      attr_reader :searches, :facts

      def initialize
        @searches = []
        @facts = []
      end

      def call(name:, city:, **facts)
        @searches << [name, city]
        @facts << facts
        []
      end
    end.new
  end

  let!(:no_photo) { create(:case, title: 'No photo case', city: 'Albany') }
  let!(:uploaded) { create(:case, title: 'Uploaded photo case').tap { |c| c.update_column(:avatar, 'face.jpg') } }
  let!(:reviewed) do
    create(:case, title: 'Reviewed photo case').tap do |c|
      c.update_column(:default_avatar_url, 'https://upload.wikimedia.org/wikipedia/commons/a/ab/Face.jpg')
    end
  end

  before do
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with('HOST', nil).and_return('staging.example.org')
  end

  it 'lists only cases with no uploaded and no reviewed photo' do
    expect(described_class.missing_photo_cases(10)).to contain_exactly(no_photo)
  end

  it 'counts a case whose default_avatar_url is a leftover upload or placeholder as having no photo' do
    leftover = create(:case, title: 'Leftover URL case').tap do |c|
      c.update_column(:default_avatar_url, 'https://ebwiki.s3.amazonaws.com/uploads/case/avatar/1/face.jpg')
    end
    placeholder = create(:case, title: 'Placeholder case').tap do |c|
      c.update_column(:default_avatar_url, '/assets/default_avatar.png')
    end

    expect(described_class.missing_photo_cases(10)).to eq([no_photo, leftover, placeholder])
  end

  it 'searches by the first subject name and the case city, and links the photo page' do
    create(:subject, case: no_photo, name: 'Jane Roe')
    text = described_class.call(limit: 10, finder: finder)

    expect(finder.searches).to eq([['Jane Roe', 'Albany']])
    expect(text).to include('Case: [Open photo finder]' \
                            "(<https://staging.example.org/cases/#{no_photo.slug}/friendly_photo>)")
  end

  it 'passes the case state and the year of the case date to the search' do
    described_class.call(limit: 1, finder: finder)

    expect(finder.facts).to eq([{ state: no_photo.state.name, year: no_photo.date.year }])
  end

  it 'uses the Railway hostname when the custom host is malformed' do
    allow(ENV).to receive(:fetch).with('HOST', nil).and_return('not a domain')
    allow(ENV).to receive(:fetch).with('RAILWAY_PUBLIC_DOMAIN', nil).and_return('app.up.railway.app')

    expect(described_class.call(finder: finder)).to include('https://app.up.railway.app/cases/')
  end

  it 'uses the Railway hostname when a custom host label is too long' do
    allow(ENV).to receive(:fetch).with('HOST', nil).and_return("#{'a' * 64}.example.org")
    allow(ENV).to receive(:fetch).with('RAILWAY_PUBLIC_DOMAIN', nil).and_return('app.up.railway.app')

    expect(described_class.call(finder: finder)).to include('https://app.up.railway.app/cases/')
  end

  it 'falls back to the case title when the case has no subject' do
    described_class.call(limit: 10, finder: finder)

    expect(finder.searches).to eq([['No photo case', 'Albany']])
  end

  it 'reports a search failure from the finder through to the list' do
    create(:subject, case: no_photo, name: 'Jane Roe')
    failing = Class.new do
      def call(name:, city:, **)
        yield 'wikimedia_commons' if name && city
        []
      end
    end.new
    text = described_class.call(limit: 1, finder: failing)

    expect(text).to include('- No photo case: wikimedia\\_commons', '1 unknown because a search failed.')
    expect(text).not_to include('None found.')
  end

  it 'stops at the limit, oldest case first' do
    create(:case, title: 'Later case')
    described_class.call(limit: 1, finder: finder)

    expect(finder.searches.map(&:first)).to eq(['No photo case'])
  end

  it 'refuses a limit outside 1 to 50' do
    expect { described_class.call(limit: 0, finder: finder) }.to raise_error(ArgumentError)
    expect { described_class.call(limit: 51, finder: finder) }.to raise_error(ArgumentError)
  end

  it 'refuses a count that is not a whole number' do
    expect { described_class.call(limit: '10', finder: finder) }
      .to raise_error(described_class::InvalidLimit, 'limit must be a whole number from 1 to 50')
    expect { described_class.call(limit: nil, finder: finder) }.to raise_error(ArgumentError)
  end

  it 'changes no case' do
    snapshot = Case.order(:id).pluck(:id, :updated_at, :avatar, :default_avatar_url)
    described_class.call(limit: 10, finder: finder)

    expect(Case.order(:id).pluck(:id, :updated_at, :avatar, :default_avatar_url)).to eq(snapshot)
  end

  it 'rejects an Active Record update while the list is built' do
    writer = Class.new do
      def call(name:, city:, **)
        Case.first.update!(summary: "#{name} #{city}")
      end
    end.new

    expect { described_class.call(limit: 1, finder: writer) }.to raise_error(ActiveRecord::ReadOnlyError)
    expect(no_photo.reload.summary).to eq('Added case')
  end
end
