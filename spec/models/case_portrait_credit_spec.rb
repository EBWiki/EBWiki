# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Case, 'clearing a reviewed portrait' do
  let(:portrait) { 'https://upload.wikimedia.org/wikipedia/commons/1/1a/Jane_Doe_portrait.jpg' }
  let(:newer) { 'https://upload.wikimedia.org/wikipedia/commons/2/2b/Jane_Doe_newer.jpg' }
  let(:this_case) do
    create(:case, default_avatar_url: portrait, portrait_creator: 'Jane Photographer',
                  portrait_license: 'CC BY 4.0')
  end

  def clear(record, seen: portrait)
    record.update(clear_reviewed_portrait: true, reviewed_portrait_seen: seen)
  end

  it 'falls back to the uploaded image and keeps the upload' do
    upload = Rack::Test::UploadedFile.new(
      Rails.root.join('app/assets/images/editcase.png'), 'image/png'
    )
    this_case.update!(avatar: upload)
    this_case.update_columns(default_avatar_url: portrait, portrait_creator: 'Jane Photographer')

    expect(clear(this_case.reload)).to be(true)

    this_case.reload
    expect(this_case.avatar?).to be(true)
    expect(this_case.default_avatar_url).to eq(this_case.avatar.url)
    expect(this_case.default_avatar_url).to include('/uploads/case/avatar/')
    expect(this_case.portrait_attribution).to be_empty
  end

  it "falls back to the uploader's default icon when there is no upload" do
    expect(clear(this_case)).to be(true)

    expect(this_case.reload.default_avatar_url).to eq(this_case.avatar.url)
    expect(this_case.default_avatar_url).to include('default-user-icon')
  end

  it 'refuses to clear a portrait chosen after the form was opened' do
    stale = Case.find(this_case.id)
    this_case.update_columns(default_avatar_url: newer, portrait_creator: 'Someone Else')

    expect(clear(stale)).to be(false)
    expect(stale.errors[:base]).to include(PortraitCredit::STALE_PORTRAIT_ERROR)

    this_case.reload
    expect(this_case.default_avatar_url).to eq(newer)
    expect(this_case.portrait_creator).to eq('Someone Else')
  end

  it 'refuses to clear when the form sent no portrait address' do
    expect(clear(this_case, seen: nil)).to be(false)

    expect(this_case.reload.default_avatar_url).to eq(portrait)
  end

  it 'changes nothing when the flag is false' do
    this_case.update!(clear_reviewed_portrait: false, city: 'Albany')

    expect(this_case.reload.default_avatar_url).to eq(portrait)
    expect(this_case.portrait_creator).to eq('Jane Photographer')
  end

  it 'does not carry the flag over to the next save' do
    clear(this_case)
    this_case.update!(default_avatar_url: portrait)

    expect(this_case.reload.default_avatar_url).to eq(portrait)
  end
end
