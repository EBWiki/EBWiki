# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Friendly photos', type: :request do
  let(:user) { create(:user) }
  let(:this_case) { create(:case, title: 'Jane Doe case', city: 'Albany') }
  let(:portrait) { 'https://upload.wikimedia.org/wikipedia/commons/1/1a/Jane_Doe_portrait.jpg' }
  let(:rights) { 'https://creativecommons.org/licenses/by/4.0/' }

  def fixture(name)
    JSON.parse(Rails.root.join('spec/fixtures/friendly_photos', name).read)
  end

  def stub_sources(
    wikipedia: fixture('wikipedia_pageimages.json'),
    rights_body: fixture('commons_rights_success.json'),
    commons: { 'query' => { 'pages' => {} } },
    openverse: fixture('openverse_empty.json'),
    wikipedia_status: 200
  )
    stub_request(:get, %r{en\.wikipedia\.org/w/api\.php})
      .to_return(status: wikipedia_status, body: wikipedia.to_json,
                 headers: { 'Content-Type' => 'application/json' })
    stub_request(:get, %r{commons\.wikimedia\.org/w/api\.php})
      .with(query: hash_including('generator' => 'search'))
      .to_return(status: 200, body: commons.to_json, headers: { 'Content-Type' => 'application/json' })
    stub_request(:get, %r{commons\.wikimedia\.org/w/api\.php})
      .with(query: hash_including('titles' => 'File:Jane_Doe_portrait.jpg'))
      .to_return(status: 200, body: rights_body.to_json, headers: { 'Content-Type' => 'application/json' })
    stub_request(:get, %r{api\.openverse\.org/v1/images})
      .to_return(status: 200, body: openverse.to_json, headers: { 'Content-Type' => 'application/json' })
  end

  before do
    create(:subject, name: 'Jane Doe', case_id: this_case.id)
  end

  describe 'GET /cases/:id/friendly_photo' do
    it 'asks a signed-in editor to sign in before searching' do
      get case_friendly_photo_path(this_case)

      expect(response).to redirect_to(new_user_session_path)
    end

    it 'shows a rights link and says when a candidate has no safe link' do
      sign_in user
      stub_sources(commons: fixture('commons_search_public_domain.json'))

      get case_friendly_photo_path(this_case)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Rights path')
      expect(response.body).to include(rights)
      expect(response.body).to include('No rights link available')
      expect(response.body).to include('Public domain')
      expect(response.body).to include('name="candidate"')
      expect(response.body).not_to include('name="license_url"')
    end

    it 'hides the image of a likely booking photo and lists it last' do
      sign_in user
      wikipedia = fixture('wikipedia_pageimages.json')
      wikipedia['query']['pages']['42']['title'] = 'Jane Doe booking photo'
      stub_sources(wikipedia: wikipedia, commons: fixture('commons_search_public_domain.json'))

      get case_friendly_photo_path(this_case)

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include(%(src="#{portrait}"))
      expect(response.body).to include('Image hidden: this looks like a booking or arrest photo.')
      expect(response.body.index('File:County_archive.jpg'))
        .to be < response.body.index('Jane Doe booking photo')
    end

    it 'says none were found when every result looks like a booking photo' do
      sign_in user
      wikipedia = fixture('wikipedia_pageimages.json')
      wikipedia['query']['pages']['42']['title'] = 'Jane Doe booking photo'
      stub_sources(wikipedia: wikipedia)

      get case_friendly_photo_path(this_case)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('None found: every result looks like a booking or arrest photo')
      expect(response.body)
        .to match(%r{<a [^>]*href="https://en\.wikipedia\.org/wiki/Jane_Doe"[^>]*>Source page</a>})
      expect(response.body).not_to include('name="candidate"')
    end

    it 'does not say none were found when a usable result is listed' do
      sign_in user
      stub_sources(commons: fixture('commons_search_public_domain.json'))

      get case_friendly_photo_path(this_case)

      expect(response.body).not_to include('None found')
    end

    %w[hidden removed].each do |status|
      it "explains, searches nothing and lists no photo when the case photo is #{status}" do
        sign_in user
        this_case.update_columns(photo_status: status)
        stub_sources(commons: fixture('commons_search_public_domain.json'))

        get case_friendly_photo_path(this_case)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('hidden or removed in review')
        expect(response.body).not_to include(
          portrait, 'Source page', 'Rights path', 'name="candidate"', 'No openly licensed photos'
        )
        expect(a_request(:get, /wikipedia\.org|wikimedia\.org|openverse\.org/))
          .not_to have_been_made
      end
    end

    it 'shows a Wikipedia portrait with unresolved rights but offers no way to apply it' do
      sign_in user
      stub_sources(rights_body: fixture('commons_rights_empty.json'))

      get case_friendly_photo_path(this_case)

      expect(response).to have_http_status(:ok)
      page = Nokogiri::HTML(response.body)
      expect(page.at_css("img[src='#{portrait}']")).not_to be_nil
      expect(response.body).to include('Wikipedia page image')
      expect(response.body).to include('no recorded license or rights path')
      expect(page.css('input[name="candidate"]')).to be_empty
    end

    it 'shows the Commons thumbnail on the card but signs the original for saving' do
      original = 'https://upload.wikimedia.org/wikipedia/commons/3/3c/Jane_Doe_at_the_library.jpg'
      preview = 'https://upload.wikimedia.org/wikipedia/commons/thumb/3/3c/' \
                'Jane_Doe_at_the_library.jpg/640px-Jane_Doe_at_the_library.jpg'
      sign_in user
      stub_sources(commons: fixture('commons_search_with_preview.json'))

      get case_friendly_photo_path(this_case)

      page = Nokogiri::HTML(response.body)
      expect(page.at_css("img[src='#{preview}']")).not_to be_nil
      expect(page.at_css("img[src='#{original}']")).to be_nil
      tokens = page.css('input[name="candidate"]').map { |input| input['value'] }
      signer = FriendlyPhotoCandidateSigner.for(this_case)
      signed_urls = tokens.map { |token| signer.read(token)&.dig(:image_url) }
      expect(signed_urls).to include(original)
      expect(signed_urls).not_to include(preview)
    end

    it 'still lists other portraits when Wikipedia fails' do
      sign_in user
      stub_sources(
        wikipedia_status: 500,
        wikipedia: { 'error' => 'unavailable' },
        commons: fixture('commons_search_public_domain.json')
      )

      get case_friendly_photo_path(this_case)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('File:County_archive.jpg')
      expect(response.body).to include('No rights link available')
    end
  end

  describe 'POST /cases/:id/friendly_photo', :versioning do
    let(:commons_page) { 'https://commons.wikimedia.org/wiki/File:Jane_Doe_portrait.jpg' }

    before { sign_in user }

    def candidate_fields(license:, license_url:, author: '', image_url: portrait)
      {
        source: 'wikipedia',
        title: 'Jane Doe',
        image_url: image_url,
        page_url: 'https://en.wikipedia.org/wiki/Jane_Doe',
        license: license,
        license_url: license_url,
        author: author,
        description: 'Jane Doe',
        likely_mugshot: '0'
      }
    end

    def signed(fields, record: this_case)
      FriendlyPhotoCandidateSigner.for(record).token(fields)
    end

    def attach(**fields)
      post case_friendly_photo_path(this_case), params: { candidate: signed(candidate_fields(**fields)) }
    end


    it 'refuses a signed choice when the case photo was hidden in review' do
      this_case.update_columns(photo_status: 'hidden', default_avatar_url: nil)

      attach(license: 'CC BY 4.0', license_url: rights)

      expect(response).to redirect_to(case_friendly_photo_path(this_case))
      expect(flash[:error]).to eq(FriendlyPhotos::ApplyCandidate::CASE_PHOTO_WITHHELD_ERROR)
      expect(this_case.reload.default_avatar_url).to be_nil
    end

    it 'returns the refusal message when the photo is hidden before the attacher acquires the row lock' do
      allow(FriendlyPhotoAttacher).to receive(:new).and_wrap_original do |original, record:, hit:|
        Case.where(id: record.id).update_all(photo_status: 'hidden', default_avatar_url: nil)
        original.call(record: record, hit: hit)
      end

      attach(license: 'CC BY 4.0', license_url: rights)

      expect(response).to redirect_to(case_friendly_photo_path(this_case))
      expect(flash[:error]).to eq(FriendlyPhotos::ApplyCandidate::CASE_PHOTO_WITHHELD_ERROR)
      expect(this_case.reload.default_avatar_url).to be_nil
    end

    it 'saves the portrait and records the label and rights link in case history' do
      attach(license: 'CC BY 4.0', license_url: rights)

      expect(response).to redirect_to(case_path(this_case))
      expect(this_case.reload.default_avatar_url).to eq(portrait)

      follow_redirect!
      expect(response.body).to include(portrait)

      get cases_history_path(this_case)
      expect(response.body).to include('CC BY 4.0')
      expect(response.body).to include(rights)
    end

    it 'credits the creator, source page and license under the portrait' do
      attach(license: 'CC BY 4.0', license_url: rights, author: 'Jane Photographer')
      follow_redirect!

      credit = Nokogiri::HTML(response.body).at_css('.portrait-credit')
      expect(credit.text.squish).to eq('Photo by Jane Photographer · Source · CC BY 4.0')
      expect(credit.at_css('a[rel~="license"]')['href']).to eq(rights)
      source = credit.css('a').find { |link| link.text == 'Source' }
      expect(source['href']).to eq('https://en.wikipedia.org/wiki/Jane_Doe')
    end

    it 'saves an image address without the spaces around it' do
      attach(license: 'CC BY 4.0', license_url: rights, image_url: "  #{portrait}\n")
      follow_redirect!

      expect(this_case.reload.default_avatar_url).to eq(portrait)
      expect(Nokogiri::HTML(response.body).at_css('img.articleImage')['src']).to eq(portrait)
    end

    it 'records the rights link when the label is blank' do
      attach(license: '', license_url: rights)

      expect(response).to redirect_to(case_path(this_case))
      version = this_case.versions.reorder(id: :desc).first
      expect(version.comment).to eq(
        "Applied reviewed profile picture 'Jane Doe' (#{rights})."
      )
    end

    it 'refuses a Wikipedia page image with unresolved rights and keeps the case photo' do
      stub_sources
      attach(license: 'Wikipedia page image', license_url: '')

      expect(response).to redirect_to(case_friendly_photo_path(this_case))
      follow_redirect!
      expect(response.body).to include('no recorded license or rights path')
      expect(this_case.reload.default_avatar_url).to be_nil
    end

    it 'refuses an unsafe rights link and leaves the case photo unchanged' do
      stub_sources
      attach(license: '', license_url: 'javascript:alert(1)')

      expect(response).to redirect_to(case_friendly_photo_path(this_case))
      follow_redirect!
      expect(response.body).to include('invalid rights path URL')
      expect(this_case.reload.default_avatar_url).to be_nil
    end
  end

  describe 'POST /cases/:id/friendly_photo with an unverified choice' do
    include ActiveSupport::Testing::TimeHelpers

    let(:fields) do
      {
        source: 'wikipedia', title: 'Jane Doe', image_url: portrait,
        page_url: 'https://en.wikipedia.org/wiki/Jane_Doe', license: 'CC BY 4.0',
        license_url: rights, author: 'Jane Photographer', description: 'Jane Doe',
        likely_mugshot: '0'
      }
    end

    before do
      sign_in user
      stub_sources
    end

    def expect_refused_unchanged
      expect(response).to redirect_to(case_friendly_photo_path(this_case))
      follow_redirect!
      expect(response.body).to include('expired or was changed')
      expect(this_case.reload.default_avatar_url).to be_nil
    end

    it 'refuses raw form fields sent without a signed choice' do
      post case_friendly_photo_path(this_case), params: fields

      expect_refused_unchanged
    end

    it 'refuses a signed choice whose contents were edited' do
      signer = FriendlyPhotoCandidateSigner.for(this_case)
      digest = signer.token(fields).split('--').last
      edited_data = signer.token(fields.merge(author: 'Someone Else')).split('--').first

      post case_friendly_photo_path(this_case), params: { candidate: "#{edited_data}--#{digest}" }

      expect_refused_unchanged
    end

    it 'refuses a choice signed for a different case' do
      other_case = create(:case, title: 'Other case')
      token = FriendlyPhotoCandidateSigner.for(other_case).token(fields)

      post case_friendly_photo_path(this_case), params: { candidate: token }

      expect_refused_unchanged
    end

    it 'refuses a choice older than one hour' do
      token = FriendlyPhotoCandidateSigner.for(this_case).token(fields)

      travel 61.minutes do
        post case_friendly_photo_path(this_case), params: { candidate: token }
      end

      expect_refused_unchanged
    end
  end

  describe 'the case page' do
    it 'offers the photo finder to a signed-in editor' do
      sign_in user

      get case_path(this_case)

      expect(response.body).to include('Find a photo')
    end

    it 'does not offer the photo finder to a guest' do
      get case_path(this_case)

      expect(response.body).not_to include('Find a photo')
    end
  end
end
