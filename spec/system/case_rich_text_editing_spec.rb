# frozen_string_literal: true

require 'rails_helper'

# Edits the case form's three rich-text fields in a real browser (headless Chrome) and saves
# them through the Rails app.
RSpec.describe 'Case rich-text editing', type: :system do
  before do
    unless ChromeLocator.new.available?
      raise 'Chrome is required for the case editor system specs in CI' if ENV['CI']

      skip 'Chrome is not installed on this machine'
    end

    driven_by CaseMapChromeDriver::NAME
  end

  let(:user) { create(:user) }
  let!(:this_case) do
    create(:case, title: 'Trix case',
                  overview: '<p>Original overview</p>',
                  litigation: '<p>Original litigation</p>',
                  community_action: '<p>Original community action</p>')
  end

  before { login_as(user, scope: :user) }

  def type_into(input_id, text)
    editor = find("trix-editor[input='#{input_id}']")
    editor.click
    editor.send_keys([:control, :end], text)
  end

  def save_case
    fill_in 'case_summary', with: 'Edited in the browser'
    click_button 'Update Case'
    expect(page).to have_content('Case was updated!')
    this_case.reload
  end

  it 'edits and saves all three rich-text fields' do
    visit "/cases/#{this_case.slug}/edit"

    type_into('case_overview', ' plus a new overview line')
    type_into('case_litigation', ' plus a new litigation line')
    type_into('case_community_action', ' plus a new community line')
    save_case

    expect(this_case.overview).to include('Original overview plus a new overview line')
    expect(this_case.litigation).to include('Original litigation plus a new litigation line')
    expect(this_case.community_action)
      .to include('Original community action plus a new community line')
  end

  it 'keeps the text of untouched rich-text fields when another field is saved' do
    visit "/cases/#{this_case.slug}/edit"

    fill_in 'case_title', with: 'Trix case renamed'
    save_case

    expect(this_case.title).to eq('Trix case renamed')
    expect(Nokogiri::HTML.fragment(this_case.overview).text).to eq('Original overview')
    expect(Nokogiri::HTML.fragment(this_case.litigation).text).to eq('Original litigation')
    expect(Nokogiri::HTML.fragment(this_case.community_action).text)
      .to eq('Original community action')
  end

  it 'loads the case form without script errors in the browser console' do
    visit "/cases/#{this_case.slug}/edit"

    expect(page).to have_css("trix-editor[input='case_overview'] div", text: 'Original overview')
    expect(BrowserConsoleErrors.read(page).messages).to be_empty
  end
end
