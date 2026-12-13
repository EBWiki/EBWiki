# frozen_string_literal: true

require 'rails_helper'

# Use cases: docs/use-cases/case-photos.md. Every case photo becomes the same
# 250x250 square on the case page, so a photo too small to fill it is refused.
feature 'Editor adds a case photo that fits' do
  let(:this_case) { FactoryBot.create(:case) }

  before { sign_in FactoryBot.create(:user) }

  scenario 'UC-01: a photo larger than the case picture is saved and shown' do
    upload_on_edit(this_case, 'portrait_400x500.png')

    expect(page).to have_content('Case was updated!')
    expect(this_case.reload.avatar).to be_present
    expect(portrait_on_case_page(this_case)).to end_with('large_avatar_portrait_400x500.png')
  end

  scenario 'UC-01: a photo exactly the size of the case picture is saved' do
    upload_on_edit(this_case, 'square_250x250.png')

    expect(page).to have_content('Case was updated!')
    expect(this_case.reload.avatar.file.filename).to eq('square_250x250.png')
  end

  scenario 'UC-01: a wide JPG photo is saved, to be cut to the square' do
    upload_on_edit(this_case, 'landscape_600x300.jpg')

    expect(page).to have_content('Case was updated!')
    expect(this_case.reload.avatar.large_avatar.url)
      .to end_with('large_avatar_landscape_600x300.jpg')
  end

  scenario 'UC-04: editor removes the current photo' do
    this_case.update!(avatar: case_photo('portrait_400x500.png'))
    visit "/cases/#{this_case.id}/edit"
    check 'Remove current image'
    fill_in 'case_summary', with: 'Removed the photo'
    click_button 'Update Case'

    expect(page).to have_content('Case was updated!')
    expect(this_case.reload.avatar).to be_blank
  end
end

feature 'Editor tries a case photo that is too small' do
  let(:this_case) { FactoryBot.create(:case) }
  let(:too_small) { 'is 200x200 pixels. Case photos must be at least 250x250 pixels' }

  before { sign_in FactoryBot.create(:user) }

  scenario 'UC-02: a photo smaller than the case picture is refused with its size' do
    upload_on_edit(this_case, 'small_200x200.png')

    expect(page).to have_content('prohibited this case from being saved')
    expect(page).to have_content(too_small)
    expect(this_case.reload.avatar).to be_blank
  end

  scenario 'UC-02: a photo wide enough but too short is refused' do
    upload_on_edit(this_case, 'short_600x180.gif')

    expect(page).to have_content('is 600x180 pixels')
    expect(this_case.reload.avatar).to be_blank
  end

  scenario 'UC-02: a too-small photo leaves the current photo in place' do
    this_case.update!(avatar: case_photo('portrait_400x500.png'))
    upload_on_edit(this_case, 'small_200x200.png')

    expect(page).to have_content(too_small)
    expect(this_case.reload.avatar.file.filename).to eq('portrait_400x500.png')
  end

  scenario 'UC-05: a new case with a too-small photo is not created' do
    visit '/cases/new'
    attach_file 'lefile_article', case_photo_path('small_200x200.png')
    click_button 'Create Case'

    expect(page).to have_content('New Case')
    expect(page).to have_content(too_small)
  end
end

feature 'Editor tries a file that is not a photo' do
  let(:this_case) { FactoryBot.create(:case) }

  before { sign_in FactoryBot.create(:user) }

  scenario 'UC-03: a text file is refused' do
    upload_on_edit(this_case, 'notes.txt')

    expect(page).to have_content('prohibited this case from being saved')
    expect(page).to have_content('txt')
    expect(this_case.reload.avatar).to be_blank
  end

  scenario 'UC-03: a file named like a photo that is not one is refused' do
    upload_on_edit(this_case, 'renamed_text.png')

    expect(page).to have_content(AvatarUploader::UNREADABLE)
    expect(this_case.reload.avatar).to be_blank
  end
end
