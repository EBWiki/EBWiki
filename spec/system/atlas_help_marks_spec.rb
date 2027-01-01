# frozen_string_literal: true

require 'rails_helper'

# The help images carry data-trigger="hover"; the script that starts the popovers must still open
# them for a keyboard.
RSpec.describe 'Help marks', type: :system do
  before do
    unless ChromeLocator.new.available?
      raise 'Chrome is required for the page evidence specs in CI' if ENV['CI']

      skip 'Chrome is not installed on this machine'
    end

    driven_by CaseMapChromeDriver::NAME
    login_as(create(:user), scope: :user)
  end

  after { Warden.test_reset! }

  it 'open on keyboard focus and close on leaving, on a case and on the new case form' do
    [case_path(create(:case)), new_case_path].each do |path|
      visit path
      all('img[data-toggle="popover"]', minimum: 1).each do |mark|
        page.execute_script('arguments[0].focus()', mark)
        expect(page).to have_css('.popover .popover-content')

        page.execute_script('arguments[0].blur()', mark)
        expect(page).to have_no_css('.popover')
      end
    end
  end
end
