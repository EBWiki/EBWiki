# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Multiple choice fields', type: :system do
  it 'names the agency search box after the field label' do
    login_as(create(:user), scope: :user)
    visit new_case_path

    expect(page).to have_css('.select2-search__field[aria-labelledby="case_agency_ids_label"]')
  end

  it 'shows every chosen agency on a wide screen' do
    names = Array.new(6) { |n| "Made Up County Sheriff Department Number #{n + 1}" }
    names.each { |name| create(:agency, name: name) }
    login_as(create(:user), scope: :user)
    page.current_window.resize_to(1440, 900)
    visit new_case_path
    page.execute_script("$('#case_agency_ids option').prop('selected', true).trigger('change')")

    expect(page).to have_css('.select2-selection__choice', count: names.size)
    hidden = page.evaluate_script(<<~JS)
      (function () {
        const box = document.querySelector('#case_agency_ids + .select2-container .select2-selection');
        const bottom = box.getBoundingClientRect().bottom;
        return Array.from(box.querySelectorAll('.select2-selection__choice'))
          .filter((choice) => choice.getBoundingClientRect().bottom > bottom + 1).length;
      })()
    JS
    expect(hidden).to eq(0)
  end

  it 'names the field and the next step in each case error' do
    login_as(create(:user), scope: :user)
    visit new_case_path
    page.execute_script("document.querySelector('#new_case').noValidate = true")
    find('#new_case input[type=submit]').click

    within('#error_explanation') do
      expect(page).to have_text('State: Please specify the state')
      expect(page).to have_text('Date: Please enter the date of death.')
      expect(page).to have_no_text('State_id')
    end
  end

  it 'offers no editing of the directory to a visitor' do
    organization = create(:organization)
    agency = create(:agency)

    [organizations_path, organization_path(organization), agencies_path,
     agency_path(agency)].each do |path|
      visit path
      expect(page).to have_css('.ebwiki-directory h1')
      expect(page).to have_no_link('Edit')
      expect(page).to have_no_link('New Organization')
    end
  end
end
