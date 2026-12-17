# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'cases Hotwire wiring', type: :request do
  let(:user) { create(:user) }

  before { sign_in user }

  # Every element that asks for a Bootstrap popover must also carry the
  # popover Stimulus controller, because nothing else initialises popovers now.
  def expect_every_popover_wired(html, at_least:)
    popovers = Nokogiri::HTML(html).css('[data-toggle="popover"]')
    expect(popovers.size).to be >= at_least
    unwired = popovers.reject { |node| node['data-controller'].to_s.split.include?('popover') }
    expect(unwired.map(&:to_html)).to be_empty
  end

  describe 'GET /cases/new' do
    before { get '/cases/new' }

    it 'wires blurb-counter Stimulus on the case form' do
      expect(response.body).to include('data-controller="blurb-counter"')
      expect(response.body).to include('blurb-counter#update')
    end

    it 'wires file-name Stimulus and removes legacy blurb/file jQuery' do
      expect(response.body).to include('data-controller="file-name"')
      expect(response.body).to include('click->file-name#browse')
      browse = Nokogiri::HTML(response.body).at_css('[data-action~="click->file-name#browse"]')
      expect(browse.name).to eq('button')
      expect(browse['type']).to eq('button')
      expect(response.body).not_to include('displayBlurbCharactersCount')
      expect(response.body).not_to include('$("#case_blurb").keyup')
      expect(response.body).not_to include("onclick=\"$('input[id=lefile_article]').click();\"")
    end

    it 'leaves adding and removing subjects to cocoon in this step' do
      expect(response.body).not_to include('data-controller="nested-form"')
      expect(response.body).to include('add_fields')
    end

    it 'wires popover Stimulus on every popover element' do
      expect_every_popover_wired(response.body, at_least: 8)
    end

    it 'wires select2 Stimulus on the agencies select and removes the inline form script' do
      expect(response.body).to match(/<select[^>]*data-controller="select2"[^>]*id="case_agency_ids"|<select[^>]*id="case_agency_ids"[^>]*data-controller="select2"/)
      expect(response.body).not_to include("$('#case_agency_ids').select2()")
      expect(response.body).not_to include("$('.datetimepicker').datetimepicker()")
    end
  end

  describe 'GET /cases/:slug' do
    let(:this_case) { create(:case) }

    before do
      3.times { create(:link, linkable: this_case) }
      get "/cases/#{this_case.slug}"
    end

    it 'wires show-more Stimulus and removes link-list jQuery collapse' do
      expect(response.body).to include('data-controller="show-more"')
      expect(response.body).to include('data-show-more-target="item"')
      expect(response.body).not_to include('li:gt(10)')
    end

    it 'wires popover Stimulus on every popover element and removes the inline popover script' do
      expect_every_popover_wired(response.body, at_least: 2)
      expect(response.body).not_to include("$('[data-toggle=\"popover\"]').popover()")
    end
  end

  describe 'GET /cases/:slug/followers' do
    let(:this_case) { create(:case) }

    before { get "/cases/#{this_case.slug}/followers" }

    it 'renders without the inline popover script' do
      expect(response).to have_http_status(200)
      expect(response.body).not_to include("$('[data-toggle=\"popover\"]').popover()")
    end
  end

  describe 'Turbo' do
    before { get '/' }

    # Not part of this step. Loading Turbo rewrites the history entry at startup
    # (even with Drive off), so reloading the case form after a failed save
    # would turn a POST into a GET, and the turbo-rails engine changes the
    # layout for requests that carry a Turbo-Frame header.
    it 'is not installed or loaded' do
      expect(Rails.root.join('Gemfile').read).not_to include('turbo-rails')
      expect(Rails.root.join('config/importmap.rb').read).not_to include('turbo')
      expect(response.body).not_to include('turbo-rails')
      expect(response.body).not_to include('turbo.min')
    end
  end

  describe 'GET /conversations/new' do
    before { get '/conversations/new' }

    it 'wires select2 Stimulus on the recipients select' do
      expect(response.body).to match(/<select[^>]*data-controller="select2"/)
    end
  end

  describe 'GET /cases/:slug with 11 links' do
    let(:this_case) { create(:case) }

    before do
      11.times { create(:link, linkable: this_case) }
      get "/cases/#{this_case.slug}"
    end

    it 'marks all 11 links as show-more items and sets the cutoff to 10' do
      expect(response.body.scan('data-show-more-target="item"').size).to eq(11)
      expect(response.body).to include('data-show-more-threshold-value="10"')
    end

    it 'wires the toggle click on the link list itself' do
      list = Nokogiri::HTML(response.body).at_css('ul#link-list')
      expect(list['data-controller']).to eq('show-more')
      expect(list['data-action'].to_s.split).to include('click->show-more#handleToggle')
    end
  end
end
