# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Memorial photos accessibility', :js do
  before do
    WebMock.disable_net_connect!(allow_localhost: true)
    state = create(:state)
    create(:case, :memorial_photo_shown, title: 'Accessible Case', state: state)
    create(:case, title: 'Name Card Case', state: state)
  end

  it 'has no serious or critical axe violations in the light theme' do
    visit memorial_photos_path

    expect(page).to have_content('Name Card Case')
    expect_no_serious_or_critical_axe_violations(page)
  end

  it 'has no serious or critical axe violations in the dark theme' do
    page.driver.browser.execute_cdp(
      'Emulation.setEmulatedMedia',
      features: [{ name: 'prefers-color-scheme', value: 'dark' }]
    )
    visit memorial_photos_path

    expect(page.evaluate_script("matchMedia('(prefers-color-scheme: dark)').matches")).to be(true)
    expect_no_serious_or_critical_axe_violations(page)
  end
end
