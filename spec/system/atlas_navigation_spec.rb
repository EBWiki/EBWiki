# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Primary navigation below 1200 px', type: :system do
  def visit_home_at_narrow_width
    page.current_window.resize_to(1100, 900)
    visit root_path
    expect(page.evaluate_script('window.innerWidth')).to be_between(992, 1199)
  end

  it 'collapses behind a Menu button that opens it' do
    visit_home_at_narrow_width

    within('.ebwiki-site-header') do
      expect(page).to have_no_link('About')
      click_button 'Menu'
      expect(page).to have_link('About')
      expect(page).to have_link('Login')
      expect(page).to have_css('button[aria-expanded="true"]', text: 'Menu')
    end
  end

  it 'stays reachable when JavaScript does not run' do
    page.driver.browser.execute_cdp('Emulation.setScriptExecutionDisabled', value: true)
    visit_home_at_narrow_width

    within('.ebwiki-site-header') do
      expect(page).to have_link('About')
      expect(page).to have_link('Login')
      expect(page).to have_field(placeholder: /./)
      expect(page).to have_no_button('Menu')
    end
  end
end

RSpec.describe 'Signed-in mobile navigation', type: :system do
  it 'reveals profile and sign-out actions through the account menu when signed in' do
    user = create(:user)
    login_as(user, scope: :user)
    page.current_window.resize_to(390, 844)
    visit root_path
    expect(page.evaluate_script('window.innerWidth')).to be < 768

    within('.ebwiki-site-header') do
      expect(page).to have_no_link(user.email)
      click_button 'Menu'
      expect(page).to have_no_link('Profile')
      find('a.dropdown-toggle', text: user.email).click
      expect(page).to have_link('Profile', href: user_path(user))
      expect(page).to have_css('a[data-method="delete"]', text: 'Log Out')
    end
  end
end
