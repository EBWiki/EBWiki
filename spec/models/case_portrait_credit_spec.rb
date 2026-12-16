# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Case, 'clearing a reviewed portrait' do
  let(:portrait) { 'https://upload.wikimedia.org/wikipedia/commons/1/1a/Jane_Doe_portrait.jpg' }
  let(:this_case) do
    create(:case, default_avatar_url: portrait, portrait_creator: 'Jane Photographer',
                  portrait_license: 'CC BY 4.0')
  end

  it 'falls back to the uploaded image when there is one' do
    allow(this_case.avatar).to receive(:url).and_return('/uploads/case/avatar/1/photo.jpg')

    this_case.update!(clear_reviewed_portrait: true)

    expect(this_case.reload.default_avatar_url).to eq('/uploads/case/avatar/1/photo.jpg')
    expect(this_case.portrait_attribution).to be_empty
  end

  it "falls back to the uploader's default icon when there is no upload" do
    this_case.update!(clear_reviewed_portrait: true)

    expect(this_case.reload.default_avatar_url).to eq(this_case.avatar.url)
    expect(this_case.default_avatar_url).to include('default-user-icon')
  end

  it 'changes nothing when the flag is false' do
    this_case.update!(clear_reviewed_portrait: false, city: 'Albany')

    expect(this_case.reload.default_avatar_url).to eq(portrait)
    expect(this_case.portrait_creator).to eq('Jane Photographer')
  end

  it 'does not carry the flag over to the next save' do
    this_case.update!(clear_reviewed_portrait: true)
    this_case.update!(default_avatar_url: portrait)

    expect(this_case.reload.default_avatar_url).to eq(portrait)
  end
end
