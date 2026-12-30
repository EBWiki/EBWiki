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

  it 'shows the photo and its credit when the photo status is shown' do
    this_case = build(:case, default_avatar_url: portrait, portrait_creator: 'Jane Photographer',
                             photo_status: 'shown')

    expect(helper.case_portrait_url(this_case)).to eq(portrait)
    expect(helper.case_portrait_attribution(this_case).creator).to eq('Jane Photographer')
  end

  %w[hidden removed].each do |status|
    it "shows no reviewed portrait, upload or credit when the photo is #{status}" do
      this_case = build(:case, default_avatar_url: portrait, portrait_creator: 'Jane Photographer',
                               photo_status: status)
      upload = build(:case, photo_status: status)
      allow(upload).to receive(:avatar?).and_return(true)

      expect(helper.case_portrait_url(this_case)).to be_nil
      expect(helper.case_portrait_attribution(this_case)).to be_nil
      expect(helper.case_portrait_url(upload)).to be_nil
    end
  end
end
