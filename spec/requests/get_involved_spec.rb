# frozen_string_literal: true

require 'rails_helper'

# The newsletter section only tells a reader to do something the site can act on.
RSpec.describe 'Get involved page', type: :request do
  let(:newsletter_url) { 'https://example.com/newsletter' }

  before do
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with('MAILCHIMP_LINK', nil) { newsletter_url }
  end

  def newsletter_section
    get '/get-involved'
    Nokogiri::HTML(response.body).css('.ebwiki-page section')
            .find { |section| section.at('h2').text.include?('newsletter') }
  end

  it 'sends a visitor to sign up' do
    expect(newsletter_section.at('a')['href']).to eq('/users/sign_up')
  end

  it 'sends a signed-in reader to the newsletter form' do
    sign_in create(:user)

    expect(newsletter_section.at('a')['href']).to eq(newsletter_url)
  end

  context 'without a newsletter form' do
    let(:newsletter_url) { nil }

    it 'leaves the section out for a signed-in reader' do
      sign_in create(:user)

      expect(newsletter_section).to be_nil
    end
  end
end
