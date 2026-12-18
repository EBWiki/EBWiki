# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FriendlyPhotoCaseExport do
  let(:out) { StringIO.new }
  let(:records) { FriendlyPhotos::CaseExport.parse(out.string, source: 'staging') }

  let!(:with_subject) do
    create(:case, title: 'Case title', city: 'Albany').tap do |c|
      c.subjects.create!(name: 'Jane Example')
      c.links.create!(url: 'https://news.example.com/jane-example')
      c.links.create!(url: 'https://news.example.org/follow-up')
    end
  end
  let!(:uploaded) { create(:case, title: 'Uploaded case').tap { |c| c.update_column(:avatar, 'face.jpg') } }

  it 'prints one line per case and a done line with the count' do
    count = described_class.call(source: 'staging', out: out)

    expect(count).to eq(Case.count)
    expect(records.size).to eq(Case.count)
    expect(FriendlyPhotos::CaseExport.expected_count(out.string)).to eq(Case.count)
  end

  it 'exports the people, place and existing image of each case' do
    described_class.call(source: 'staging', out: out)
    by_id = records.index_by(&:case_id)

    expect(by_id[with_subject.id]).to have_attributes(
      source: 'staging', slug: with_subject.slug, city: 'Albany', subject_names: ['Jane Example'],
      source_urls: %w[https://news.example.com/jane-example https://news.example.org/follow-up]
    )
    expect(by_id[uploaded.id].photo_reference).to eq('uploaded:face.jpg')
  end

  it 'refuses writes while it runs' do
    allow(Case).to receive(:includes).and_wrap_original do |original, *args|
      expect { Case.first.update_column(:city, 'Changed') }.to raise_error(ActiveRecord::ReadOnlyError)
      original.call(*args)
    end

    described_class.call(source: 'staging', out: out)

    expect(with_subject.reload.city).to eq('Albany')
  end
end
