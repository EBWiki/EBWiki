# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CasesHelper, type: :helper do
  let(:portrait) { 'https://upload.wikimedia.org/wikipedia/commons/1/1a/Jane_Doe_portrait.jpg' }

  it 'shows a reviewed portrait when an upload is also stored' do
    this_case = build(:case, default_avatar_url: portrait)
    allow(this_case).to receive(:avatar?).and_return(true)

    expect(helper.case_portrait_url(this_case)).to eq(portrait)
  end

  it 'shows a reviewed portrait saved with surrounding spaces as an absolute address' do
    this_case = build(:case, default_avatar_url: "  #{portrait}\n")

    expect(helper.case_portrait_url(this_case)).to eq(portrait)
  end

  it 'shows the upload when the stored address is not an allowed image host' do
    this_case = build(:case, default_avatar_url: '/uploads/case/avatar/1/photo.jpg')
    avatar = instance_double(AvatarUploader)
    large = instance_double(CarrierWave::Uploader::Base, url: '/uploads/large.png')
    allow(this_case).to receive(:avatar?).and_return(true)
    allow(this_case).to receive(:avatar).and_return(avatar)
    allow(avatar).to receive(:large_avatar).and_return(large)

    expect(helper.case_portrait_url(this_case)).to eq('/uploads/large.png')
  end

  it 'credits a reviewed portrait and not an upload' do
    credited = build(:case, default_avatar_url: portrait, portrait_creator: 'Jane Photographer')
    upload = build(:case, default_avatar_url: '/uploads/case/avatar/1/photo.jpg',
                          portrait_creator: 'Jane Photographer')

    expect(helper.case_portrait_attribution(credited).creator).to eq('Jane Photographer')
    expect(helper.case_portrait_attribution(upload)).to be_nil
    expect(helper.case_portrait_attribution(build(:case, default_avatar_url: portrait))).to be_nil
  end

  describe '#case_reviewed_portrait_url' do
    it 'returns the reviewed portrait address' do
      expect(helper.case_reviewed_portrait_url(build(:case, default_avatar_url: portrait))).to eq(portrait)
    end

    it 'returns nil for an upload address or no address' do
      upload = build(:case, default_avatar_url: '/uploads/case/avatar/1/photo.jpg')

      expect(helper.case_reviewed_portrait_url(upload)).to be_nil
      expect(helper.case_reviewed_portrait_url(build(:case, default_avatar_url: nil))).to be_nil
    end
  end

  describe '#reviewed_portrait_seen_value' do
    it 'preserves a blank submitted token when clear_reviewed_portrait is checked' do
      this_case = build(:case, default_avatar_url: portrait)
      allow(this_case).to receive(:reviewed_portrait_token).and_return('current-token')
      this_case.clear_reviewed_portrait = true
      this_case.reviewed_portrait_seen = ''

      expect(helper.reviewed_portrait_seen_value(this_case)).to eq('')
    end

    it 'preserves a missing submitted token as blank when clear_reviewed_portrait is checked' do
      this_case = build(:case, default_avatar_url: portrait)
      allow(this_case).to receive(:reviewed_portrait_token).and_return('current-token')
      this_case.clear_reviewed_portrait = true
      this_case.reviewed_portrait_seen = nil

      expect(helper.reviewed_portrait_seen_value(this_case)).to eq('')
    end
  end

  describe '#avatar_seen_value' do
    it 'preserves a blank submitted token when remove_avatar is checked' do
      this_case = build(:case)
      allow(this_case).to receive(:avatar_token).and_return('current-avatar-token')
      this_case.remove_avatar = true
      this_case.avatar_seen = ''

      expect(helper.avatar_seen_value(this_case)).to eq('')
    end

    it 'returns the current avatar token when remove_avatar is unchecked' do
      this_case = build(:case)
      allow(this_case).to receive(:avatar_token).and_return('current-avatar-token')
      this_case.remove_avatar = false

      expect(helper.avatar_seen_value(this_case)).to eq('current-avatar-token')
    end
  end
end
