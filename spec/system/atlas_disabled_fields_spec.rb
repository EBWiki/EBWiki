# frozen_string_literal: true

require 'rails_helper'

# An admin sees another person's details in fields that cannot be changed.
RSpec.describe 'Disabled fields', type: :system do
  before do
    unless ChromeLocator.new.available?
      raise 'Chrome is required for the page evidence specs in CI' if ENV['CI']

      skip 'Chrome is not installed on this machine'
    end

    driven_by CaseMapChromeDriver::NAME
    login_as(create(:admin), scope: :user)
  end

  after { Warden.test_reset! }

  it 'does not look editable' do
    visit edit_user_path(create(:user))

    style = page.evaluate_script(<<~JS)
      (function () {
        const field = getComputedStyle(document.querySelector('#user_name:disabled'));
        return [field.borderBottomStyle, field.backgroundColor, field.cursor];
      })()
    JS

    expect(style).to match(['dashed', satisfy { |fill| fill != 'rgba(0, 0, 0, 0)' }, 'not-allowed'])
  end
end
