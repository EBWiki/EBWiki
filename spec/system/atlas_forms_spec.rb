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
end
