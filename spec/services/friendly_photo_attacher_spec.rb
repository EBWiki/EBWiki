# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FriendlyPhotoAttacher, :versioning do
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

  it 'adds a rights sentence when the portrait address is already saved' do
    this_case.update!(default_avatar_url: portrait)
    described_class.new(record: this_case, hit: hit).call
    comments = this_case.versions.reorder(id: :asc).pluck(:comment)

    expect(comments.last).to include(rights)
    expect(comments[0...-1]).to all(satisfy { |comment| comment.to_s.exclude?(rights) })
  end

  it 'rolls the portrait back when the history write fails' do
    attacher = described_class.new(record: this_case, hit: hit)
    allow(attacher).to receive(:rewrite_new_version).and_raise(ActiveRecord::ActiveRecordError)

    expect { attacher.call }.to raise_error(ActiveRecord::ActiveRecordError)
    expect(this_case.reload.default_avatar_url).to be_nil
  end
end
