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
        dry_run: true,
        fix_db: true
      ).call

      row = report.results.first
      expect(row.malformed).to be(true)
      expect(row.corrected_filename).to eq('sample.jpg')
      expect(row.copied_keys).to include(
        'uploads/case/avatar/4385/sample.jpg',
        'uploads/case/avatar/4385/large_avatar_sample.jpg'
      )
      expect(this_case).not_to have_received(:update_column)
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

    it 'records a target upload error and continues with the next case' do
      first = case_row(id: 1, avatar: 'a.jpg')
      second = case_row(id: 2, avatar: 'b.jpg')
      target = double('fog_target')
      allow(target).to receive(:exists?).and_return(false)
      uploads = 0
      allow(target).to receive(:upload_object) do
        uploads += 1
        raise described_class::TargetError, 'upload failed' if uploads == 1
      end

      report = described_class.new(
        source: legacy_source_stub,
        target: target,
        scope: [first, second],
        dry_run: false,
        regenerator: nil
      ).call

      expect(report.results.size).to eq(2)
      expect(report.results.first.errors).not_to be_empty
      expect(report.results.second.errors).to eq([])
    end

    it 'records regeneration errors instead of aborting the run' do
      this_case = case_row(id: 4, avatar: 'face.jpg')
      target = double('fog_target')
      allow(target).to receive(:exists?).and_return(false)
      allow(target).to receive(:upload_object)
      regenerator = instance_double(EBWiki::CaseAvatarVersionRegenerator)
      allow(regenerator).to receive(:regenerate_missing_versions).and_raise(
        described_class::RegenerationError, 'not an image'
      )

      report = described_class.new(
        source: legacy_source_stub,
        target: target,
        regenerator: regenerator,
        scope: [this_case],
        dry_run: false
      ).call

      expect(report.results.first.errors.join).to include('regenerate:')
    end
  end
end