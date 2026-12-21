# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FriendlyPhotoAttacher, :versioning do
  include ActiveSupport::Testing::TimeHelpers

  let(:this_case) { create(:case) }
  let(:portrait) { 'https://upload.wikimedia.org/wikipedia/commons/1/1a/Jane_Doe_portrait.jpg' }
  let(:rights) { 'https://creativecommons.org/licenses/by/4.0/' }
  let(:hit) do
    FriendlyPhotos::Hit.new(
      source: 'wikipedia', title: 'Jane Doe', image_url: portrait,
      page_url: 'https://en.wikipedia.org/wiki/Jane_Doe', license: 'CC BY 4.0',
      license_url: rights, author: '', description: 'Jane Doe', likely_mugshot: false
    )
  end

  it 'refuses to attach when the case photo was hidden in review, and saves nothing' do
    this_case.update_columns(photo_status: 'hidden', default_avatar_url: nil)
    versions_before = this_case.versions.count

    expect { described_class.new(record: this_case, hit: hit).call }
      .to raise_error(ArgumentError, FriendlyPhotos::ApplyCandidate::CASE_PHOTO_WITHHELD_ERROR)
    expect(this_case.reload.default_avatar_url).to be_nil
    expect(this_case.versions.count).to eq(versions_before)
  end

  it 'rechecks photo_status under the row lock when another editor hides the photo concurrently' do
    versions_before = this_case.versions.count
    Case.where(id: this_case.id).update_all(photo_status: 'hidden', default_avatar_url: nil)

    expect { described_class.new(record: this_case, hit: hit).call }
      .to raise_error(FriendlyPhotoAttacher::Rejected, FriendlyPhotos::ApplyCandidate::CASE_PHOTO_WITHHELD_ERROR)
    expect(this_case.reload.default_avatar_url).to be_nil
    expect(this_case.versions.count).to eq(versions_before)
  end

  it 'saves the creator, source page and license with a named-creator CC BY portrait' do
    credited = hit.dup.tap { |h| h.author = 'Jane Photographer' }
    described_class.new(record: this_case, hit: credited).call
    this_case.reload

    expect(this_case.portrait_creator).to eq('Jane Photographer')
    expect(this_case.portrait_source_url).to eq('https://en.wikipedia.org/wiki/Jane_Doe')
    expect(this_case.portrait_license).to eq('CC BY 4.0')
    expect(this_case.portrait_license_url).to eq(rights)
  end

  it 'adds a rights sentence when the portrait address is already saved' do
    this_case.update!(default_avatar_url: portrait)
    described_class.new(record: this_case, hit: hit).call
    comments = this_case.versions.reorder(id: :asc).pluck(:comment)

    expect(comments.last).to include(rights)
    expect(comments[0...-1]).to all(satisfy { |comment| comment.to_s.exclude?(rights) })
  end

  it 'adds a new history row each time the same portrait is chosen again' do
    described_class.new(record: this_case, hit: hit).call
    first = this_case.versions.reorder(id: :desc).first

    described_class.new(record: this_case, hit: hit).call
    rows = this_case.versions.reorder(id: :desc).to_a

    expect(rows.first.id).not_to eq(first.id)
    expect(rows.first.comment).to include(rights)
    expect(rows.find { |row| row.id == first.id }.comment).to eq(first.comment)
  end

  it 'dates a history row for an already-saved portrait at the time it is chosen' do
    travel_to(Time.zone.local(2026, 1, 5, 9, 0, 0)) { this_case.update!(default_avatar_url: portrait) }
    chosen_at = Time.zone.local(2026, 3, 2, 14, 30, 0)

    travel_to(chosen_at) { described_class.new(record: this_case, hit: hit).call }
    newest = this_case.versions.reorder(id: :desc).first

    expect(newest.comment).to include(rights)
    expect(newest.created_at).to be_within(1.second).of(chosen_at)
  end

  it "leaves another case's history alone" do
    other_case = create(:case)
    other_case.update!(blurb: 'Other blurb', summary: 'Other summary')
    described_class.new(record: this_case, hit: hit).call

    other_comments = other_case.versions.pluck(:comment)

    expect(other_comments).to include('Other summary')
    expect(other_comments).to all(satisfy { |comment| comment.to_s.exclude?(rights) })
    expect(this_case.versions.reorder(id: :desc).pick(:comment)).to include(rights)
  end

  it 'rolls the portrait back when the history write fails' do
    attacher = described_class.new(record: this_case, hit: hit)
    allow(attacher).to receive(:rewrite_new_version).and_raise(ActiveRecord::ActiveRecordError)

    expect { attacher.call }.to raise_error(ActiveRecord::ActiveRecordError)
    expect(this_case.reload.default_avatar_url).to be_nil
  end

  # Two connections: the attacher pauses after its first history read while an
  # editor saves an ordinary change. The editor's version must keep its own
  # summary, and the rights sentence must go on a version of its own.
  it 'keeps the summary of an edit that overlaps a portrait reapply' do
    this_case.update!(default_avatar_url: portrait)
    attacher = described_class.new(record: this_case, hit: hit)
    paused = Queue.new
    resume = Queue.new
    allow(attacher).to receive(:newest_version_id).and_wrap_original do |original|
      original.call.tap do
        paused << true
        resume.pop
      end
    end

    photo = Thread.new { ActiveRecord::Base.connection_pool.with_connection { attacher.call } }
    paused.pop
    edit = Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do
        Case.find(this_case.id).update!(blurb: 'Edited blurb', summary: 'Editor summary')
      end
    end
    edit.join(0.5)
    resume << true
    [photo, edit].each(&:join)

    comments = this_case.versions.reorder(id: :asc).pluck(:comment)
    expect(comments.last(2)).to contain_exactly('Editor summary', include(rights))
  end
end
