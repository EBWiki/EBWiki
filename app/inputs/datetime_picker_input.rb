# frozen_string_literal: true

# Datetime Picker for simple_form
class DatetimePickerInput < DatePickerInput
  private

  def display_value
    "#{dates.date(value)} #{value.strftime('%H:%M')}"
  end

  def picker_pattern
    "#{dates.picker_pattern} HH:mm"
  end
end
