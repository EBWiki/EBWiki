# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CasesHelper, type: :helper do
  let(:portrait) { 'https://upload.wikimedia.org/wikipedia/commons/1/1a/Jane_Doe_portrait.jpg' }

  describe '#case_died_subtitle' do
    let(:state) { build(:state_ny) }
    let(:this_case) do
      build(:case, city: 'Albany', state: state, date: Date.new(2024, 3, 14))
    end

    before do
      allow(helper).to receive(:visitor_dates).and_return(VisitorDates.new('mdy'))
    end
    it 'reads as died on the date in the city and state' do
      expect(helper.case_died_subtitle(this_case)).to eq('Died March 14, 2024, in Albany, New York')
    end
  end

  describe '#case_no_photo_label' do
    it 'names the subject and notes that no photograph is on file' do
      expect(helper.case_no_photo_label('Sample Person'))
        .to eq('Sample Person, no photograph on file')
    end
  end

  describe '#case_subject_initials' do
    it 'uses up to two initials from the subject name' do
      expect(helper.case_subject_initials('Sample Person')).to eq('SP')
    end
  end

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

  it 'shows a reviewed portrait in a case list' do
    this_case = build(:case, default_avatar_url: portrait)

    expect(helper.case_list_photo_url(this_case)).to eq(portrait)
  end

  it 'keeps a hidden or removed photo out of a case list' do
    %w[hidden removed].each do |status|
      this_case = build(:case, default_avatar_url: portrait, photo_status: status)

      expect(helper.case_list_photo_url(this_case)).to be_nil
    end
  end

  it 'shows no photo in a case list when there is neither a portrait nor an upload' do
    this_case = build(:case, default_avatar_url: nil)
    allow(this_case).to receive(:avatar?).and_return(false)

    expect(helper.case_list_photo_url(this_case)).to be_nil
  end

  it 'credits a reviewed portrait and not an upload' do
    credited = build(:case, default_avatar_url: portrait, portrait_creator: 'Jane Photographer')
    upload = build(:case, default_avatar_url: '/uploads/case/avatar/1/photo.jpg',
                          portrait_creator: 'Jane Photographer')

    expect(helper.case_portrait_attribution(credited).creator).to eq('Jane Photographer')
    expect(helper.case_portrait_attribution(upload)).to be_nil
    expect(helper.case_portrait_attribution(build(:case, default_avatar_url: portrait))).to be_nil
  end
end
