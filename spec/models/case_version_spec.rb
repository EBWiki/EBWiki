# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CaseVersion, :versioning do
  let(:this_case) { create(:case) }
  let(:photo_comment) { "#{described_class::PHOTO_CHOICE_PREFIX} 'Jane Doe' (CC BY 4.0)." }

  def edit!(summary)
    this_case.reload.update!(blurb: "Blurb for #{summary}", summary: summary)
  end

  def photo_row!(url)
    this_case.reload.tap do |record|
      record.history_comment = photo_comment
      record.paper_trail_event = described_class::PHOTO_CHOICE_EVENT
    end.update!(default_avatar_url: url)
  end

  it 'is the history class cases use' do
    edit!('First edit')

    expect(this_case.versions.first).to be_a(described_class)
  end

  it 'tells a photo choice from an ordinary edit by its event, not its comment' do
    expect(described_class.new(event: described_class::PHOTO_CHOICE_EVENT)).to be_photo_choice
    expect(described_class.new(event: 'update', comment: 'Fixed the date')).not_to be_photo_choice
    expect(described_class.new(event: 'update', comment: photo_comment)).not_to be_photo_choice
  end

  it 'splits rows into photo choices and ordinary edits, counting blank comments as edits' do
    edit!('First edit')
    photo_row!('https://upload.wikimedia.org/a.jpg')
    this_case.versions.reorder(:id).first.update!(comment: nil)

    rows = described_class.with_item_keys('Case', this_case.id)

    expect(rows.photo_choices.pluck(:comment)).to eq([photo_comment])
    expect(rows.ordinary_edits.count).to eq(2)
  end

  it 'counts an ordinary edit whose summary reads like a photo choice as an ordinary edit' do
    edit!(photo_comment)
    4.times { |i| photo_row!("https://upload.wikimedia.org/#{i}.jpg") }
    rows = this_case.versions.not_creates

    expect(rows.ordinary_edits.pluck(:comment)).to eq([photo_comment])
    expect(rows.photo_choices.count).to eq(3)
  end

  it 'trims only the group the new row belongs to' do
    3.times { |i| edit!("Edit #{i}") }
    4.times { |i| photo_row!("https://upload.wikimedia.org/#{i}.jpg") }
    rows = this_case.versions.not_creates

    expect(rows.photo_choices.count).to eq(3)
    expect(rows.ordinary_edits.pluck(:comment)).to contain_exactly('Edit 0', 'Edit 1', 'Edit 2')
  end

  it 'does not touch another case when trimming' do
    other = create(:case)
    other.update!(blurb: 'Other blurb', summary: 'Other edit')
    4.times { |i| edit!("Edit #{i}") }

    expect(other.versions.pluck(:comment)).to include('Other edit')
  end
end
