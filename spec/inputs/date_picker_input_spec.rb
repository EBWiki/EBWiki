# frozen_string_literal: true

require 'rails_helper'

RSpec.describe DatePickerInput, type: :view do
  it 'marks the calendar button so the date picker opens when it is clicked' do
    form = SimpleForm::FormBuilder.new(:case, Case.new, view, {})

    html = Capybara.string(form.input(:date, as: :date_picker))

    expect(html).to have_css('.input-group.datetimepicker button.datepickerbutton')
  end
end
