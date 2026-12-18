# frozen_string_literal: true

# Steps for the case photo use cases (features/case_photos). Uploads go
# through the real edit and new case forms with the test photos in
# spec/fixtures/files/case_photos.

NOT_SAVED = 'prohibited this case from being saved'

Given('I am signed in as an editor') do
  login_as(create(:user), scope: :user)
end

Given('a case exists') do
  @case = create(:case)
end

Given('the case already has the photo {string}') do |name|
  @case.update!(avatar: case_photo(name))
end

When("I upload {string} on the case's edit page") do |name|
  upload_on_edit(@case, name)
end

When("I remove the case's photo") do
  visit "/cases/#{@case.id}/edit"
  check 'Remove current image'
  fill_in 'case_summary', with: 'Removed the photo'
  click_button 'Update Case'
end

When('I start a new case with the photo {string}') do |name|
  @cases_before = Case.count
  visit '/cases/new'
  attach_file 'lefile_article', case_photo_path(name)
  click_button 'Create Case'
end

Then('I see {string}') do |text|
  expect(page).to have_content(text)
end

Then('the case is not saved') do
  expect(page).to have_content(NOT_SAVED)
end

Then('the case is not created') do
  expect(page).to have_content('New Case')
  expect(Case.count).to eq(@cases_before)
end

Then("the case's photo is {string}") do |name|
  expect(@case.reload.avatar.file.filename).to eq(name)
end

Then('the case has no photo') do
  expect(@case.reload.avatar).to be_blank
end

Then('the case page shows the case picture made from {string}') do |name|
  expect(portrait_on_case_page(@case)).to end_with("large_avatar_#{name}")
end

Given('a proposed photo that is {word} pixels') do |size|
  @sheet = ProposedPhotoSheet.new(size)
end

When('I build the contact sheet') do
  @sheet.html
end

Then('the photo is drawn as a 250x250 square') do
  expect(@sheet).to be_square
end

Then('the size line reads {string}') do |note|
  expect(@sheet.size_note).to eq(note)
end

Then('the size line is plain') do
  expect(@sheet).not_to be_marked_red
end

Then('the size line is marked red') do
  expect(@sheet).to be_marked_red
end
