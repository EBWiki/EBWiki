# frozen_string_literal: true

require 'rails_helper'
require 'support/made_up_portrait'

# Phone and desktop evidence for every page that shares the site layout, using made-up records
# only. An example fails when a page does not render, when something on it or in an opened menu
# is drawn over something else, or when a page has a tap target under 44 px or a stored picture
# that did not load. See PageEvidence for the files.
RSpec.describe 'Page evidence', type: :system, versioning: true do
  include PageEvidence

  PHOTO_NAME = 'atlas-evidence-made-up.png'

  around do |example|
    original_app = Capybara.app
    Capybara.app = CaseMapTileStub.app
    example.run
  ensure
    Capybara.app = original_app
    Warden.test_reset!
  end

  before do
    unless ChromeLocator.new.available?
      raise 'Chrome is required for the page evidence specs in CI' if ENV['CI']

      skip 'Chrome is not installed on this machine'
    end

    driven_by CaseMapChromeDriver::NAME
    stub_const('MapsHelper::CASE_MAP_TILE_URL', CaseMapTileStub::URL_TEMPLATE)
    allow(FriendlyPhotoFinder).to receive(:call).and_return([])
  end

  let(:state) { create(:state_ny) }
  let(:gender) { create(:gender) }
  let(:ethnicity) { create(:ethnicity) }
  # The profile page prints the last sign-in date and fails without one, so the
  # made-up reader has signed in before.
  let(:reader) do
    create(:user, name: 'Sample Reader', email: 'reader@example.com',
                  last_sign_in_at: Time.zone.local(2026, 12, 1, 9, 0))
  end
  let(:admin) { create(:admin, name: 'Sample Editor', email: 'editor@example.com') }
  let(:agency) do
    create(:agency, name: 'Example City Police Department', city: 'Albany', state: state)
  end
  let(:organization) do
    create(:organization, name: 'Example Justice Project', avatar: nil,
                          description: 'A made-up organization used for screenshots.')
  end

  def made_up_case(title, subject_name, latitude:, longitude:, date:)
    record = create(:case, title: title, city: 'Albany', state: state, date: date,
                           overview: 'A made-up overview. ' * 30,
                           litigation: 'A made-up account of the court case.',
                           community_action: 'A made-up account of what neighbours did.',
                           blurb: 'A made-up summary of what happened, used for screenshots.')
    record.subjects.create!(name: subject_name, age: 30, gender: gender, ethnicity: ethnicity)
    record.update_columns(latitude: latitude, longitude: longitude)
    record
  end

  # Made by one made-up person and edited by another, so the history page names both.
  let!(:main_case) do
    record = PaperTrail.request(whodunnit: admin.id) do
      made_up_case('Sample Person of Albany', 'Sample Person',
                   latitude: 42.6526, longitude: -73.7562, date: Date.new(2020, 3, 4))
    end
    PaperTrail.request(whodunnit: reader.id) do
      create(:link, linkable: record, url: 'https://example.com/a-made-up-report',
                    title: 'A made-up news report about this case')
      create(:comment, user: reader, commentable: record, content: 'A made-up comment.')
      record.agencies << agency
      record.update!(overview: "#{record.overview} Edited.", summary: 'Added a made-up detail')
      reader.follow(record)
    end
    record
  end

  # A stored upload so case lists and the case page show a filled photo slot. The
  # file is written straight to disk, so no image tool is needed.
  def give_made_up_photo(record)
    record.update_columns(avatar: PHOTO_NAME)
    directory = Rails.public_path.join("uploads/case/avatar/#{record.id}")
    FileUtils.mkdir_p(directory)
    ['', 'large_avatar_', 'medium_avatar_'].each do |prefix|
      file = directory.join("#{prefix}#{PHOTO_NAME}")
      File.binwrite(file, MadeUpPortrait.png)
      made_up_files << file
    end
  end

  let(:made_up_files) { [] }

  after { made_up_files.each { |file| FileUtils.rm_f(file) } }

  before do
    give_made_up_photo(
      made_up_case('Another Example of Albany', 'Another Example',
                   latitude: 42.6601, longitude: -73.7701, date: Date.new(2018, 7, 9))
    )
    made_up_case('Third Example With A Much Longer Name To Wrap', 'Third Example',
                 latitude: 42.6401, longitude: -73.7401, date: Date.new(2015, 1, 2))
    organization
  end

  def open_page(path, ready: 'body.ebwiki-body')
    visit path
    expect(page).to have_css(ready, wait: 20)
    # A redirect to another page must not be saved under this page's name.
    expect(page).to have_current_path(path)
  end

  def submit_unchecked(form)
    page.execute_script('document.querySelector(arguments[0]).noValidate = true', form)
    find("#{form} input[type=submit]").click
  end

  def capture_paths(paths)
    paths.each { |name, path| capture(name) { open_page(path) } }
  end

  # How many lines the footer links take.
  def footer_link_lines
    page.evaluate_script(<<~JAVASCRIPT)
      new Set(Array.from(document.querySelectorAll('.ebwiki-footer-nav a'),
                         link => Math.round(link.getBoundingClientRect().top))).size
    JAVASCRIPT
  end

  # Whether the drawn globe sits inside the screen. Its frame hides anything that spills out,
  # so the page's own width would not show it.
  def globe_on_screen?
    page.evaluate_script(<<~JAVASCRIPT)
      Array.from(document.querySelectorAll('#globe-viewport canvas')).some(canvas => {
        const box = canvas.getBoundingClientRect();
        return box.height > 0 && box.width > 0 && box.left >= 0 &&
          box.right <= document.documentElement.clientWidth;
      })
    JAVASCRIPT
  end

  # Whether at least one tile on screen has map imagery. An empty load queue alone would also
  # pass for a globe whose tiles all failed.
  def globe_map_drawn?
    page.evaluate_script(<<~JAVASCRIPT)
      window.__ebwikiGlobeViewer.scene.globe._surface._tilesToRender.some((tile) =>
        tile.data.imagery.some((part) => Boolean(part.readyImagery)))
    JAVASCRIPT
  end

  # Whether the map credit links are shown wholly inside the globe, so no press area is cut off.
  def globe_credits_inside?
    page.evaluate_script(<<~JAVASCRIPT)
      (function () {
        const viewer = document.querySelector('#globe-viewport .cesium-viewer').getBoundingClientRect();
        const links = Array.from(document.querySelectorAll('#globe-viewport .cesium-viewer-bottom a'))
          .filter((link) => link.getClientRects().length > 0);
        return links.some((link) => link.textContent.includes('OpenStreetMap')) &&
          links.flatMap((link) => Array.from(link.getClientRects())).every((box) =>
            box.top >= viewer.top && box.bottom <= viewer.bottom &&
            box.left >= viewer.left && box.right <= viewer.right);
      })()
    JAVASCRIPT
  end

  # Presses where the first case is, as a reader would: its group, or its own pin.
  def press_globe_pin
    x, y = page.evaluate_script(<<~JAVASCRIPT)
      (function () {
        const viewer = window.__ebwikiGlobeViewer;
        const entity = viewer.dataSources.get(0).entities.values[0];
        const at = Cesium.SceneTransforms.worldToWindowCoordinates(
          viewer.scene, entity.position.getValue(viewer.clock.currentTime));
        const box = viewer.scene.canvas.getBoundingClientRect();
        return [box.left + at.x, box.top + at.y];
      })()
    JAVASCRIPT
    page.driver.browser.action.move_to_location(x.round, y.round).click.perform
  end

  # Draws every case as its own pin, as when a reader has zoomed far enough in.
  def show_single_pins
    page.evaluate_async_script(<<~JAVASCRIPT)
      const done = arguments[arguments.length - 1];
      const viewer = window.__ebwikiGlobeViewer;
      const cases = viewer.dataSources.get(0);
      const first = cases.entities.values[0];
      cases.clustering.enabled = false;
      // Wait until a press where the first case is would land on a single pin.
      const check = () => {
        const at = Cesium.SceneTransforms.worldToWindowCoordinates(
          viewer.scene, first.position.getValue(viewer.clock.currentTime));
        const picked = at && viewer.scene.pick(at);
        if (picked && picked.id && !Array.isArray(picked.id) && picked.id.billboard) return done(true);
        setTimeout(check, 100);
      };
      check();
    JAVASCRIPT
  end

  # The panel slides in, so its picture waits for the slide to end.
  def wait_for_info_box
    page.evaluate_async_script(<<~JAVASCRIPT)
      const done = arguments[arguments.length - 1];
      const panel = document.querySelector('.cesium-infoBox');
      Promise.allSettled(panel.getAnimations().map((slide) => slide.finished)).then(() => done(true));
    JAVASCRIPT
  end

  def info_box_below_buttons?
    page.evaluate_script(<<~JAVASCRIPT)
      document.querySelector('.cesium-infoBox').getBoundingClientRect().top >=
        document.querySelector('.cesium-viewer-toolbar .cesium-home-button').getBoundingClientRect().bottom
    JAVASCRIPT
  end

  # Brings the last map credit into view, as the keyboard does, and reports how far the frame
  # moved. A frame that moves pushes the globe buttons against its top edge.
  def globe_frame_scroll
    page.evaluate_script(<<~JAVASCRIPT)
      (function () {
        const frame = document.getElementById('globe-viewport');
        frame.querySelector('.cesium-credit-expand-link').scrollIntoView({ block: 'center' });
        return frame.scrollTop + frame.querySelector('.cesium-viewer').scrollTop;
      })()
    JAVASCRIPT
  end

  # The globe draws its map after the page is ready, so its picture waits until the tiles in
  # view have stayed loaded for a few seconds.
  def wait_for_globe_tiles
    page.evaluate_async_script(<<~JAVASCRIPT)
      const done = arguments[arguments.length - 1];
      const globe = window.__ebwikiGlobeViewer.scene.globe;
      let settled = 0;
      const check = () => {
        settled = globe.tilesLoaded ? settled + 1 : 0;
        if (settled < 12) return setTimeout(check, 250);
        done(true);
      };
      setTimeout(check, 1000);
    JAVASCRIPT
  end

  def case_map_ready
    '#case-location-map[data-case-map-state="ready"]'
  end

  it 'captures the case, map and search pages a visitor reaches' do
    capture('home') do
      open_page('/')
      # The load check in PageEvidence needs the picture to be there at all.
      expect(page).to have_css(".ebwiki-case-record img[src*='#{PHOTO_NAME}']")
      # Measured with the site's own font, not the wider one shown while it loads.
      wait_for_fonts
      # Footer links stay on one line only on wide screens; narrow widths wrap by design.
      if page.evaluate_script('window.innerWidth >= 1280')
        expect(footer_link_lines).to eq(1)
      end
    end
    capture('case') { open_page("/cases/#{main_case.slug}", ready: case_map_ready) }
    capture('map') { open_page('/maps', ready: '#map-container[data-case-map-state="ready"]') }
    globe_webgl = nil
    capture('globe') do
      open_page('/maps/globe', ready: 'body.ebwiki-body')
      if page.has_css?('#globe-no-webgl:not([hidden])', wait: 5)
        globe_webgl = false
        expect(page).to have_link('flat map')
      else
        globe_webgl = true
        expect(page).to have_css('#globe-viewport[data-case-count]', wait: 20)
        expect(globe_on_screen?).to be(true)
        wait_for_globe_tiles
        expect(globe_map_drawn?).to be(true), 'no map tile was drawn on the globe'
        expect(globe_frame_scroll).to eq(0), 'something overflows the globe frame, so it can scroll'
        expect(globe_credits_inside?).to be(true), 'a map credit link is cut off by the globe frame'
      end
    end
    if globe_webgl
      capture('globe-selected') do
        open_page('/maps/globe', ready: '#globe-viewport[data-case-count]')
        wait_for_globe_tiles
        press_globe_pin
        expect(page).to have_css('.cesium-infoBox-visible .cesium-infoBox-title', text: '3 cases')
        wait_for_info_box
        expect(info_box_below_buttons?).to be(true), 'the case panel covers the globe buttons'
        within_frame(find('.cesium-infoBox-iframe')) { expect(page).to have_css("a[href*='/cases/']", count: 3) }
      end
      # A single pin opens its own case.
      open_page('/maps/globe', ready: '#globe-viewport[data-case-count]')
      wait_for_globe_tiles
      show_single_pins
      press_globe_pin
      within_frame(find('.cesium-infoBox-visible .cesium-infoBox-iframe')) do
        expect(page).to have_link('Open case', href: %r{/cases/})
      end
    end
    capture_paths(
      'case-history' => "/cases/#{main_case.slug}/history",
      'case-followers' => "/cases/#{main_case.slug}/followers",
      'case-comments' => "/cases/#{main_case.slug}/comments",
      'search' => '/search?query=Sample',
      'search-empty' => '/search?query=zzzz',
      'agencies' => '/agencies',
      'agency' => "/agencies/#{agency.slug}",
      'organizations' => '/organizations',
      'organization' => "/organizations/#{organization.id}",
      'profile' => "/users/#{reader.slug}"
    )
    expect(broken_pages).to be_empty
    expect(overlaps).to be_empty
    expect(faults).to be_empty
  end

  it 'captures the sign-in, sign-up, password and static pages' do
    capture_paths(
      'sign-in' => '/users/sign_in',
      'sign-up' => '/users/sign_up',
      'password-forgot' => '/users/password/new',
      'password-reset' => '/users/password/edit?reset_password_token=made-up',
      'confirmation' => '/users/confirmation/new',
      'about' => '/about',
      'guidelines' => '/guidelines',
      'how-to-help' => '/how-to-help',
      'get-involved' => '/get-involved',
      'instructions' => '/instructions',
      'javascript-lab' => '/javascript_lab'
    )
    capture('sign-in-error') do
      open_page('/users/sign_in')
      fill_in 'user_email', with: 'nobody@example.com'
      fill_in 'user_password', with: 'not-the-password'
      find('#new_user input[type=submit]').click
      expect(page).to have_css('.alert')
      # A message stays close to the page it is about.
      expect(page.evaluate_script(<<~JAVASCRIPT)).to be <= 56
        document.querySelector('main h1').getBoundingClientRect().top -
          document.querySelector('.alert').getBoundingClientRect().bottom
      JAVASCRIPT
    end
    capture('sign-up-errors') do
      open_page('/users/sign_up')
      submit_unchecked('#new_user')
      expect(page).to have_css('#error_explanation, .has-error, .alert')
    end
    expect(broken_pages).to be_empty
    expect(overlaps).to be_empty
    expect(faults).to be_empty
  end

  it 'captures the pages a signed-in reader reaches' do
    conversation = admin.send_message(reader, 'A made-up message.', 'A made-up subject')
                        .conversation
    login_as(reader, scope: :user)
    capture('home-signed-in') { open_page('/') }
    capture('case-signed-in') do
      open_page("/cases/#{main_case.slug}", ready: case_map_ready)
    end
    capture_paths(
      'account' => '/users/edit',
      'profile-own' => "/users/#{reader.slug}",
      'profile-edit' => "/users/#{reader.slug}/edit",
      'mailbox-inbox' => '/mailbox/inbox',
      'mailbox-sent' => '/mailbox/sent',
      'mailbox-trash' => '/mailbox/trash',
      'conversation-new' => '/conversations/new',
      'conversation' => "/conversations/#{conversation.id}",
      'case-new' => '/cases/new',
      'case-edit' => "/cases/#{main_case.slug}/edit",
      'case-photos' => "/cases/#{main_case.slug}/friendly_photo",
      'agency-new' => '/agencies/new',
      'agency-edit' => "/agencies/#{agency.slug}/edit"
    )
    capture('case-new-errors') do
      open_page('/cases/new')
      submit_unchecked('#new_case')
      expect(page).to have_css('#error_explanation')
      # The date hint sits under a field with an error and carries no error mark.
      expect(page).to have_css('.has-error #case_date_hint')
      expect(page.evaluate_script(<<~JAVASCRIPT)).to eq('none')
        getComputedStyle(document.querySelector('#case_date_hint'), '::before').content
      JAVASCRIPT
    end
    expect(broken_pages).to be_empty
    expect(overlaps).to be_empty
    expect(faults).to be_empty
  end

  def open_menu(account:)
    open_page('/')
    header = find('#ebwiki-site-header')
    if header.has_button?('Menu', wait: 2)
      header.click_button('Menu')
      unless account
        expect(header).to have_link('Login', visible: true)
        expect(header).to have_link('Sign Up', visible: true)
      end
    end
    return unless account

    header.find('.dropdown-toggle').click
    expect(header).to have_css('.dropdown.open .dropdown-menu')
  end

  it 'finds nothing covered in the opened menus' do
    capture_menu('menu-visitor', '390', '#ebwiki-site-header') { open_menu(account: false) }
    login_as(reader, scope: :user)
    %w[390 1440].each do |size|
      capture_menu('menu-account', size, '#ebwiki-site-header') { open_menu(account: true) }
    end
    expect(broken_pages).to be_empty
    expect(overlaps).to be_empty
    expect(faults).to be_empty
  end

  it 'finds nothing too small in an opened agency list or pin card' do
    capture_menu('pin-card', '390', '.leaflet-popup') do
      open_page("/cases/#{main_case.slug}", ready: case_map_ready)
      find('#case-location-map .leaflet-marker-icon').click
      expect(page).to have_css('.leaflet-popup-close-button')
      expect(page).to have_css('.case-map-popup a', text: main_case.title)
    end
    login_as(reader, scope: :user)
    capture_menu('agency-picker', '390', '.select2-dropdown') do
      open_page("/cases/#{main_case.slug}/edit")
      page.execute_script("$('#case_agency_ids').select2('open')")
      expect(page).to have_css('.select2-results__option[aria-selected]', text: agency.name)
    end
    expect(broken_pages).to be_empty
    expect(overlaps).to be_empty
    expect(faults).to be_empty
  end

  it 'captures the pages an administrator reaches' do
    reader
    login_as(admin, scope: :user)
    capture_paths(
      'organization-new' => '/organizations/new',
      'organization-edit' => "/organizations/#{organization.id}/edit",
      'profile-edit-by-admin' => "/users/#{reader.slug}/edit"
    )
    expect(broken_pages).to be_empty
    expect(overlaps).to be_empty
    expect(faults).to be_empty
  end

  it 'captures the static error pages' do
    %w[404 422 500].each do |code|
      capture("error-#{code}") { open_page("/#{code}.html", ready: 'body') }
    end
    expect(broken_pages).to be_empty
    expect(overlaps).to be_empty
    expect(faults).to be_empty
  end
end
