# frozen_string_literal: true

require 'rails_helper'

# The home page case list must end before the page buttons and the footer start, so nothing is
# drawn on top of a case.
RSpec.describe 'Home page layout', type: :system do
  before do
    state = FactoryBot.create(:state)
    FactoryBot.create_list(:case, 13, state: state)
  end

  def edge(selector, side)
    page.evaluate_script("document.querySelector('#{selector}').getBoundingClientRect().#{side}")
  end

  # Screenshots of made-up records go to tmp/screenshots for the pull request evidence.
  def save_evidence(name, width, height)
    page.current_window.resize_to(width, page.evaluate_script('document.documentElement.scrollHeight') + 200)
    FileUtils.mkdir_p(Rails.root.join('tmp/screenshots'))
    page.save_screenshot(Rails.root.join("tmp/screenshots/#{name}.png").to_s)
    page.current_window.resize_to(width, height)
  end

  { 'phone' => [390, 844], 'desktop' => [1440, 900] }.each do |screen, (width, height)|
    it "keeps the case list clear of what follows it on a #{screen}" do
      page.current_window.resize_to(width, height)
      visit root_path
      expect(page).to have_css('.pagination')
      save_evidence("home-#{screen}", width, height)

      list_end = edge('#front-gallery > li:last-child', 'bottom')
      expect(edge('.pagination', 'top')).to be >= list_end
      expect(edge('footer', 'top')).to be >= list_end
      expect(edge('footer', 'top')).to be >= edge('#front-sidebar', 'bottom')
    end
  end
end
