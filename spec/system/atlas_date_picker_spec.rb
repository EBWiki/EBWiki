# frozen_string_literal: true

require 'rails_helper'

# The calendar on the case form must open next to its field, inside the screen.
RSpec.describe 'Date picker placement', type: :system do
  include PageEvidence

  before do
    unless ChromeLocator.new.available?
      raise 'Chrome is required for the page evidence specs in CI' if ENV['CI']

      skip 'Chrome is not installed on this machine'
    end

    driven_by CaseMapChromeDriver::NAME
    login_as(create(:user), scope: :user)
  end

  after { Warden.test_reset! }

  def open_picker
    visit new_case_path
    page.execute_script(<<~JAVASCRIPT)
      $('.datetimepicker').filter(function () { return $(this).data('DateTimePicker'); })
        .first().data('DateTimePicker').show();
    JAVASCRIPT
    expect(page).to have_css('.bootstrap-datetimepicker-widget')
  end

  # Gap in pixels between the field and the calendar above or below it, and whether the calendar
  # stays between the left and right edges of the screen.
  def placement
    page.evaluate_script(<<~JAVASCRIPT)
      (function () {
        const widget = document.querySelector('.bootstrap-datetimepicker-widget');
        const box = widget.getBoundingClientRect();
        const field = widget.parentElement.getBoundingClientRect();
        return [Math.min(Math.abs(box.top - field.bottom), Math.abs(field.top - box.bottom)),
                box.left >= 0 && box.right <= window.innerWidth];
      })()
    JAVASCRIPT
  end

  def chosen_day_color
    page.evaluate_script(<<~JAVASCRIPT)
      getComputedStyle(document.querySelector('.bootstrap-datetimepicker-widget td.active'))
        .backgroundColor
    JAVASCRIPT
  end

  # The arrows are for pointers and touch screen readers. The calendar closes when focus leaves the
  # field, so a keyboard opens it and changes month from the field itself.
  it 'opens and changes month from the keyboard' do
    visit new_case_path
    field = find_by_id('case_date')
    heading = '.bootstrap-datetimepicker-widget th.picker-switch'

    field.send_keys(:down)
    shown = Date.strptime(find(heading).text, '%B %Y')

    field.send_keys(:page_down)
    expect(page).to have_css(heading, text: shown.next_month.strftime('%B %Y'))

    field.send_keys(:page_up)
    expect(page).to have_css(heading, text: shown.strftime('%B %Y'))
  end

  # The shortest side, in pixels, of anything the selector matches.
  def smallest_side(selector)
    page.evaluate_script(<<~JAVASCRIPT, selector)
      Math.min(...Array.from(document.querySelectorAll(arguments[0]),
        (cell) => Math.min(cell.getBoundingClientRect().width, cell.getBoundingClientRect().height)))
    JAVASCRIPT
  end

  it 'keeps month and year choices large enough to press' do
    switch = '.bootstrap-datetimepicker-widget th.picker-switch'
    { 'date-picker-months' => 1, 'date-picker-years' => 2 }.each do |name, presses|
      capture_menu(name, '390', '.bootstrap-datetimepicker-widget') do
        open_picker
        presses.times { find(switch).click }
        choice = ".bootstrap-datetimepicker-widget td span.#{name.split('-').last.chomp('s')}"
        expect(page).to have_css(choice, minimum: 12)
        expect(smallest_side(choice)).to be >= 43.5
      end
    end
    expect(broken_pages).to be_empty
    expect(overlaps).to be_empty
    expect(faults).to be_empty
  end

  %w[390 1440].each do |size|
    it "opens next to the date field at #{size} wide" do
      capture_menu('date-picker', size, '.bootstrap-datetimepicker-widget') do
        open_picker
        gap, inside = placement
        expect(gap).to be <= 16
        expect(inside).to be(true)
        { prev: 'Previous', next: 'Next' }.each do |side, name|
          expect(page).to have_css(".bootstrap-datetimepicker-widget th.#{side}[role=button][aria-label=#{name}]")
        end
        expect(chosen_day_color).to eq('rgb(35, 75, 130)')
      end
      expect(broken_pages).to be_empty
      expect(overlaps).to be_empty
      expect(faults).to be_empty
    end
  end
end
