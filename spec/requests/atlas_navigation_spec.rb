# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Atlas navigation', type: :request do
  it 'lets keyboard users bypass the primary navigation' do
    get '/'
    page = Capybara.string(response.body)
    expect(page).to have_css('body > a:first-child[href="#main"]', text: 'Skip to content')
    expect(page).to have_css('main#main[tabindex="-1"]', count: 1)
    expect(page).to have_css('button[aria-controls="ebwiki-header-menu"][aria-expanded="false"]')
    expect(page).to have_css('nav#ebwiki-header-menu[aria-label="Primary"] a', text: 'Login')
    expect(page).to have_css('nav[aria-label="Footer"]')
  end

  it 'gives the globe page the same way past the navigation' do
    get '/maps/globe'
    page = Capybara.string(response.body)
    expect(page).to have_css('body > a:first-child[href="#main"]', text: 'Skip to content')
    expect(page).to have_css('main#main[tabindex="-1"]', count: 1)
  end

  it 'keeps account actions available when signed in' do
    sign_in create(:user)
    get '/'
    page = Capybara.string(response.body)
    expect(page).to have_css('nav#ebwiki-header-menu a', text: 'Profile')
    expect(page).to have_css('nav#ebwiki-header-menu a[data-method="delete"]', text: 'Log Out')
    expect(page).to have_no_css('nav#ebwiki-header-menu a', text: 'Login')
  end
end
