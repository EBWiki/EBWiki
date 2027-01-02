# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Dates in the visitor\'s order', type: :request do
  let(:user) { create(:user) }
  let(:this_case) { create(:case, date: Date.new(2026, 4, 3)) }
  let(:other_day) { Date.new(2026, 1, 15) }

  def language(tag)
    { 'Accept-Language' => tag }
  end

  def field_value(name)
    Nokogiri::HTML(response.body).at_css("##{name}")['value']
  end

  before { sign_in user }

  { 'en-US' => ['04/03/2026', 'April 3, 2026'], 'en-GB' => ['03/04/2026', '3 April 2026'],
    'es-US' => ['03/04/2026', '3 April 2026'] }
    .each do |tag, (typed, long)|
      it "shows, saves and reads back April 3 for #{tag}" do
        get edit_case_path(this_case), headers: language(tag)
        expect(field_value('case_date')).to eq(typed)
        order = field_value('date_order')

        # Start from another day, so a save that does nothing is caught.
        this_case.update_columns(date: other_day)
        patch case_path(this_case), headers: language(tag),
                                    params: { date_order: order, case: { date: typed, summary: 'Same day' } }
        expect(response).to be_redirect
        expect(this_case.reload.date).to eq(Date.new(2026, 4, 3))

        get case_path(this_case), headers: language(tag)
        expect(response.body).to include(long)
        expect(response.headers['Vary']).to include('Accept-Language')
      end
    end

  it 'reads a typed date in the order the form showed, not the order of the later request' do
    patch case_path(this_case), headers: language('en-GB'),
                                params: { date_order: 'mdy', case: { date: '02/01/2026', summary: 'Moved' } }

    expect(this_case.reload.date).to eq(Date.new(2026, 2, 1))
  end

  it 'saves a new case from an ISO date' do
    state = create(:state)

    post cases_path, headers: language('en-GB'),
                     params: { date_order: 'dmy',
                               case: { title: 'ISO day', date: '2026-04-03', city: 'Albany',
                                       state_id: state.id, overview: 'Overview', summary: 'Added',
                                       blurb: 'Blurb' } }

    expect(Case.find_by!(title: 'ISO day').date).to eq(Date.new(2026, 4, 3))
  end

  it 'keeps the stored date when a pre-release edit form saves without date_order' do
    this_case.update_columns(date: Date.new(2020, 3, 4))
    patch case_path(this_case), headers: language('en-GB'),
                                params: { case: { date: this_case.date.strftime('%B %-d, %Y'),
                                                  summary: 'Same day' } }

    expect(this_case.reload.date).to eq(Date.new(2020, 3, 4))
  end

  it 'keeps the stored date when a pre-release US form saves the long date unchanged' do
    this_case.update_columns(date: Date.new(2020, 3, 4))
    patch case_path(this_case), headers: language('en-US'),
                                params: { case: { date: 'March 4, 2020', summary: 'Same day' } }

    expect(this_case.reload.date).to eq(Date.new(2020, 3, 4))
  end

  it 'reads a changed numeric date day-first on a pre-release US form' do
    this_case.update_columns(date: Date.new(2026, 4, 3))
    patch case_path(this_case), headers: language('en-US'),
                                params: { case: { date: '05/03/2026', summary: 'Moved' } }

    expect(this_case.reload.date).to eq(Date.new(2026, 3, 5))
  end

  it 'saves a day-first correction when digits would match stored April 3 as month-first' do
    this_case.update_columns(date: Date.new(2026, 4, 3))
    patch case_path(this_case), headers: language('en-US'),
                                params: { case: { date: '04/03/2026', summary: 'Moved to March 4' } }

    expect(this_case.reload.date).to eq(Date.new(2026, 3, 4))
  end

  it 'does not keep the stored date when a pre-release form clears the date field' do
    patch case_path(this_case), headers: language('en-US'),
                                params: { case: { date: '', summary: 'Moved' } }

    expect(response).not_to be_redirect
    expect(response.body).to include('Please enter the date of death.')
    expect(this_case.reload.date).to eq(Date.new(2026, 4, 3))
  end

  it 'creates a new case from the visible numeric date without ISO conversion' do
    state = create(:state)

    post cases_path, headers: language('en-GB'),
                     params: { date_order: 'dmy',
                               case: { title: 'Numeric day', date: '03/04/2026', city: 'Albany',
                                       state_id: state.id, overview: 'Overview', summary: 'Added',
                                       blurb: 'Blurb' } }

    expect(Case.find_by!(title: 'Numeric day').date).to eq(Date.new(2026, 4, 3))
  end

  it 'does not raise when a written year-month-day is impossible' do
    expect do
      patch case_path(this_case), headers: language('en-CA'),
                                  params: { date_order: 'ymd', case: { date: '2026 April 31',
                                                                       summary: 'Moved' } }
    end.not_to raise_error

    expect(response).to have_http_status(:ok)
    expect(field_value('case_date')).to eq('2026 April 31')
    expect(response.body).to include('Please enter a real date as YYYY-MM-DD.')
    expect(this_case.reload.date).to eq(Date.new(2026, 4, 3))
  end

  { 'en-US' => 'MM/DD/YYYY', 'en-GB' => 'DD/MM/YYYY' }.each do |tag, pattern|
    it "says beside a blank date field which order to type for #{tag}" do
      get new_case_path, headers: language(tag)

      page = Nokogiri::HTML(response.body)
      hint = page.at_css("##{page.at_css('#case_date')['aria-describedby']}")
      expect(hint.text.strip).to eq("Type the date as #{pattern}.")
    end
  end

  it 'keeps a refused date in the field' do
    patch case_path(this_case), headers: language('en-CA'),
                                params: { date_order: 'ymd', case: { date: '04/03/1990', summary: 'Moved' } }

    expect(field_value('case_date')).to eq('04/03/1990')
    expect(response.body).to include('Please enter a real date as YYYY-MM-DD.')
    expect(this_case.reload.date).to eq(Date.new(2026, 4, 3))
  end

  it 'keeps the order the refused date was typed in' do
    patch case_path(this_case), headers: language('en-US'),
                                params: { date_order: 'ymd', case: { date: '04/03/1990', summary: 'Moved' } }

    expect(field_value('date_order')).to eq('ymd')
  end

  it 'asks for a date, not a format, when none was typed' do
    patch case_path(this_case), headers: language('en-GB'),
                                params: { date_order: 'dmy', case: { date: '', summary: 'Moved' } }

    expect(response.body).to include('Please enter the date of death.')
    expect(response.body).not_to include('Please enter a real date')
  end

  it 'names the format when a new case has a date that does not exist' do
    post cases_path, headers: language('en-GB'),
                     params: { date_order: 'dmy',
                               case: { title: 'Not a day', date: '31/02/2026', city: 'Albany' } }

    expect(response.body).to include('Please enter a real date as DD/MM/YYYY.')
  end

  ['2026-02-31', 'April 31, 2026', 'April 2026', 'March 2026'].each do |typed|
    it "keeps #{typed} in the field, since it is not a day" do
      patch case_path(this_case), headers: language('en-CA'),
                                  params: { date_order: 'ymd', case: { date: typed, summary: 'Moved' } }

      expect(field_value('case_date')).to eq(typed)
      expect(response.body).to include('Please enter a real date as YYYY-MM-DD.')
      expect(this_case.reload.date).to eq(Date.new(2026, 4, 3))
    end
  end

  it 'shows the profile of someone who has never signed in' do
    get user_path(create(:user))

    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include('Last seen')
  end

  { 'en-US' => '12/31/2025 15:04:05', 'en-GB' => '31/12/2025 15:04:05' }.each do |tag, written|
    it "writes the profile and history timestamps for #{tag}" do
      at = Time.zone.local(2025, 12, 31, 15, 4, 5)
      # Signing in moves the current time into the last one, so set both.
      user.update_columns(current_sign_in_at: at, last_sign_in_at: at)
      this_case.versions.create!(event: 'update', created_at: at, whodunnit: user.id.to_s)
      written = written.sub('15:04:05', '3:04:05 PM') if tag == 'en-US'

      get "/cases/#{this_case.slug}/history", headers: language(tag)
      expect(response.body).to include("Date: #{written}")

      get user_path(user), headers: language(tag)
      expect(response.body).to include("Last seen at #{written}")
    end
  end
end
