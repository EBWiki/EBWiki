# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Case, 'clearing a reviewed portrait' do
  let(:portrait) { 'https://upload.wikimedia.org/wikipedia/commons/1/1a/Jane_Doe_portrait.jpg' }
  let(:newer) { 'https://upload.wikimedia.org/wikipedia/commons/2/2b/Jane_Doe_newer.jpg' }
  let(:this_case) do
    create(:case, default_avatar_url: portrait, portrait_creator: 'Jane Photographer',
                  portrait_license: 'CC BY 4.0')
  end

  def clear(record, seen: record.reviewed_portrait_token)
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
    seen = stale.reviewed_portrait_token
    this_case.update_columns(default_avatar_url: newer, portrait_creator: 'Someone Else')

    expect(clear(stale, seen:)).to be(false)
    expect(stale.errors[:base]).to include(PortraitCredit::STALE_PORTRAIT_ERROR)
    expect(stale.clear_reviewed_portrait).to be(false)

    this_case.reload
    expect(this_case.default_avatar_url).to eq(newer)
    expect(this_case.portrait_creator).to eq('Someone Else')
  end

  it 'refuses to clear when the same portrait URL was re-selected with a newer selection', :versioning do
    hit = FriendlyPhotos::Hit.new(
      source: 'commons',
      title: 'Jane Doe portrait',
      image_url: portrait,
      page_url: 'https://commons.wikimedia.org/wiki/File:Jane_Doe_portrait.jpg',
      author: 'Jane Photographer',
      license: 'CC BY 4.0',
      license_url: 'https://creativecommons.org/licenses/by/4.0/',
      description: 'Jane Doe',
      likely_mugshot: false
    )
    FriendlyPhotoAttacher.new(record: this_case, hit:).call
    stale = Case.find(this_case.id)
    seen = stale.reviewed_portrait_token

    # Another editor re-selects the exact same URL (same or updated credit)
    FriendlyPhotoAttacher.new(record: Case.find(this_case.id), hit:).call

    expect(clear(stale, seen:)).to be(false)
    expect(stale.errors[:base]).to include(PortraitCredit::STALE_PORTRAIT_ERROR)
    expect(this_case.reload.default_avatar_url).to eq(portrait)
    expect(this_case.portrait_creator).to eq('Jane Photographer')
  end

  it 'refuses to clear when the same portrait URL has updated credit metadata' do
    stale = Case.find(this_case.id)
    seen = stale.reviewed_portrait_token
    this_case.update_columns(portrait_creator: 'Updated Photographer')

    expect(clear(stale, seen:)).to be(false)
    expect(stale.errors[:base]).to include(PortraitCredit::STALE_PORTRAIT_ERROR)
    expect(this_case.reload.portrait_creator).to eq('Updated Photographer')
  end

  it 'keeps the reviewed portrait when only the underlying upload is removed' do
    upload = Rack::Test::UploadedFile.new(
      Rails.root.join('app/assets/images/editcase.png'), 'image/png'
    )
    this_case.update!(avatar: upload)
    this_case.update_columns(
      default_avatar_url: portrait,
      portrait_creator: 'Jane Photographer',
      portrait_license: 'CC BY 4.0'
    )

    reloaded = this_case.reload
    expect(reloaded.update(remove_avatar: '1', avatar_seen: reloaded.avatar_token, clear_reviewed_portrait: false)).to be(true)

    this_case.reload
    expect(this_case.avatar?).to be(false)
    expect(this_case.default_avatar_url).to eq(portrait)
    expect(this_case.portrait_creator).to eq('Jane Photographer')
  end

  it 'removes both the upload and the reviewed portrait when both boxes are checked' do
    upload = Rack::Test::UploadedFile.new(
      Rails.root.join('app/assets/images/editcase.png'), 'image/png'
    )
    this_case.update!(avatar: upload)
    this_case.update_columns(
      default_avatar_url: portrait,
      portrait_creator: 'Jane Photographer',
      portrait_license: 'CC BY 4.0'
    )

    reloaded = this_case.reload
    seen = reloaded.reviewed_portrait_token
    expect(reloaded.update(remove_avatar: '1', avatar_seen: reloaded.avatar_token, clear_reviewed_portrait: '1', reviewed_portrait_seen: seen)).to be(true)

    this_case.reload
    expect(this_case.avatar?).to be(false)
    expect(this_case.default_avatar_url).to include('default-user-icon')
    expect(this_case.portrait_attribution).to be_empty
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

  describe 'stale uploaded image removal guard' do
    let(:first_upload) do
      Rack::Test::UploadedFile.new(
        Rails.root.join('app/assets/images/editcase.png'), 'image/png'
      )
    end
    let(:replacement_upload) do
      Rack::Test::UploadedFile.new(
        Rails.root.join('app/assets/images/help_icon.png'), 'image/png'
      )
    end

    it 'refuses to remove an uploaded image replaced after the form was opened' do
      this_case.update!(avatar: first_upload)
      stale = Case.find(this_case.id)
      seen_avatar = stale.avatar_token

      this_case.update!(avatar: replacement_upload)

      expect(stale.update(remove_avatar: '1', avatar_seen: seen_avatar)).to be(false)
      expect(stale.errors[:base]).to include(PortraitCredit::STALE_AVATAR_ERROR)
      expect(ActiveModel::Type::Boolean.new.cast(stale.remove_avatar)).to be(false)
      expect(this_case.reload.avatar?).to be(true)
      expect(this_case.avatar_identifier).to eq('help_icon.png')
    end

    it 'refuses to remove an uploaded image when avatar_seen is blank' do
      this_case.update!(avatar: first_upload)

      expect(this_case.reload.update(remove_avatar: '1', avatar_seen: '')).to be(false)
      expect(this_case.errors[:base]).to include(PortraitCredit::STALE_AVATAR_ERROR)
      expect(this_case.reload.avatar?).to be(true)
    end

    it 'still refuses after edit history has been trimmed', :versioning do
      this_case.update!(avatar: first_upload)
      3.times { |i| this_case.update!(overview: "Albany #{i}") }
      stale = Case.find(this_case.id)
      seen_avatar = stale.avatar_token

      this_case.update!(avatar: first_upload.tap(&:rewind))
      3.times { |i| this_case.update!(overview: "Troy #{i}") }

      expect(stale.update(remove_avatar: '1', avatar_seen: seen_avatar)).to be(false)
      expect(stale.errors[:base]).to include(PortraitCredit::STALE_AVATAR_ERROR)
      expect(this_case.reload.avatar?).to be(true)
    end

    it 'refuses to remove an uploaded image re-uploaded with the same filename', :versioning do
      this_case.update!(avatar: first_upload)
      stale = Case.find(this_case.id)
      seen_avatar = stale.avatar_token

      same_name_upload = Rack::Test::UploadedFile.new(
        Rails.root.join('app/assets/images/editcase.png'), 'image/png'
      )
      this_case.update!(avatar: same_name_upload)

      expect(stale.update(remove_avatar: '1', avatar_seen: seen_avatar)).to be(false)
      expect(stale.errors[:base]).to include(PortraitCredit::STALE_AVATAR_ERROR)
      expect(this_case.reload.avatar?).to be(true)
    end
  end
end
