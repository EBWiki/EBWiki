# frozen_string_literal: true

require 'rails_helper'

RSpec.describe EBWiki::CaseAvatarBackfill do
  def case_row(id:, avatar:, photo_hidden: false, photo_removed: false)
    double(
      'case',
      id: id,
      photo_hidden?: photo_hidden,
      photo_removed?: photo_removed
    ).tap do |record|
      allow(record).to receive(:read_attribute).with(:avatar).and_return(avatar)
      allow(record).to receive(:update_column)
    end
  end

  def legacy_source_stub
    double('legacy_source').tap do |source|
      allow(source).to receive(:object_status).and_return(:present)
      allow(source).to receive(:exists?).and_return(true)
      allow(source).to receive(:read).and_return('bytes')
      allow(source).to receive(:content_type).and_return('image/jpeg')
    end
  end

  describe '#call' do
    it 'dry-run reports malformed avatar columns without writing' do
      this_case = case_row(
        id: 4385,
        avatar: 'uploads/case/avatar/4385/uploads/case/avatar/4385/sample.jpg'
      )

      report = described_class.new(
        source: legacy_source_stub,
        scope: [this_case],
        dry_run: true
      ).call

      row = report.results.first
      expect(row.malformed).to be(true)
      expect(row.corrected_filename).to eq('sample.jpg')
      expect(row.copied_keys).to include(
        'uploads/case/avatar/4385/sample.jpg',
        'uploads/case/avatar/4385/large_avatar_sample.jpg'
      )
    end

    it 'skips hidden and removed photos' do
      hidden = case_row(id: 1, avatar: 'x.jpg', photo_hidden: true)
      removed = case_row(id: 2, avatar: 'y.jpg', photo_removed: true)

      report = described_class.new(
        source: legacy_source_stub,
        scope: [hidden, removed],
        dry_run: true
      ).call

      reasons = report.results.map(&:skipped_reason)
      expect(reasons).to contain_exactly('photo_hidden', 'photo_removed')
    end

    it 'copies objects on execute' do
      this_case = case_row(id: 3, avatar: 'face.jpg')
      target = double('fog_target')
      allow(target).to receive(:exists?).and_return(false)
      allow(target).to receive(:upload_object)
      source = legacy_source_stub

      described_class.new(
        source: source,
        target: target,
        scope: [this_case],
        dry_run: false,
        regenerator: nil
      ).call

      expect(target).to have_received(:upload_object).at_least(:once)
    end
  end
end