# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Following cases on the Get involved page', type: :request do
  def following_section
    get '/get-involved'
    Nokogiri::HTML(response.body).css('section').find { |section| section.at_css('h2').text == 'Following cases' }
  end

  it 'asks a signed-out visitor to log in first' do
    section = following_section

    expect(section.text.squish).to start_with('Following cases Log in first. Pick a case')
    expect(section.at_css("a[href='#{new_user_session_path}']").text).to eq('Log in')
  end

  it 'does not ask a signed-in visitor to log in or sign up' do
    sign_in create(:user)

    expect(following_section.text).not_to include('Log in')
    page = Nokogiri::HTML(response.body)
    expect(page.css("a[href='#{new_user_registration_path}']")).to be_empty
  end
end
