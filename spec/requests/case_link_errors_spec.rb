# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'A resource link with no address', type: :request do
  it 'names the field and says what to do' do
    sign_in create(:user)

    post cases_path, params: { case: attributes_for(:case).merge(
      state_id: create(:state).id, links_attributes: { '0' => { title: 'Made-up report', url: '' } }
    ) }

    page = Nokogiri::HTML(response.body).at_css('#error_explanation').text.squish
    expect(page).to include("Link's web address: needs to be filled in, or remove the link")
  end
end
