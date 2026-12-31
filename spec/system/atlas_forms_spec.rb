# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Multiple choice fields', type: :system do
  it 'names the agency search box after the field label' do
    login_as(create(:user), scope: :user)
    visit new_case_path

    expect(page).to have_css('.select2-search__field[aria-labelledby="case_agency_ids_label"]')
  end
end
