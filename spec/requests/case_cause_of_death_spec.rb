# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'The cause of death on the edit case form', type: :request do
  it 'keeps every recorded cause selected, so saving does not clear it' do
    sign_in create(:user)
    record = create(:case)

    Case.cause_of_deaths.each_key do |cause|
      record.update!(cause_of_death: cause, summary: 'Set a made-up cause')
      get edit_case_path(record)

      selected = Nokogiri::HTML(response.body).css('#case_cause_of_death option[selected]')
      expect(selected.pluck('value')).to eq([cause])
    end
  end

  it 'offers an empty choice first when no cause is recorded' do
    sign_in create(:user)
    record = create(:case)
    record.update_columns(cause_of_death: nil)

    get edit_case_path(record)

    page = Nokogiri::HTML(response.body)
    first = page.at_css('#case_cause_of_death option')
    expect([first['value'], first.text]).to eq(['', 'Not yet known'])
    expect(page.css('#case_cause_of_death option[selected]')).to be_empty
  end
end
