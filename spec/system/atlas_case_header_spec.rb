# frozen_string_literal: true

require 'rails_helper'
require 'support/made_up_portrait'

# Case page header order matches the Light Atlas case spec (portrait, share row, editors row).
RSpec.describe 'Case page header', type: :system do
  around do |example|
    original_app = Capybara.app
    Capybara.app = CaseMapTileStub.app
    example.run
  ensure
    Capybara.app = original_app
  end

  before do
    unless ChromeLocator.new.available?
      raise 'Chrome is required for the page evidence specs in CI' if ENV['CI']

      skip 'Chrome is not installed on this machine'
    end

    driven_by CaseMapChromeDriver::NAME
    stub_const('MapsHelper::CASE_MAP_TILE_URL', CaseMapTileStub::URL_TEMPLATE)
  end

  let(:state) { create(:state_ny) }
  let(:portrait_files) { [] }

  let(:this_case) do
    record = create(:case, city: 'Albany', state: state, date: Date.new(2020, 3, 4),
                           latitude: 42.6526, longitude: -73.7562)
    record.subjects.create!(name: 'Sample Person', age: 30,
                            gender: create(:gender), ethnicity: create(:ethnicity))
    record
  end

  let(:case_with_portrait) do
    record = create(:case, city: 'Albany', state: state, date: Date.new(2020, 3, 4),
                           latitude: 42.6526, longitude: -73.7562)
    record.subjects.create!(name: 'Sample Person', age: 30,
                            gender: create(:gender), ethnicity: create(:ethnicity))
    attach_case_portrait(record)
    record
  end

  def attach_case_portrait(record)
    photo_name = 'atlas-case-header-portrait.png'
    record.update_columns(avatar: photo_name)
    directory = Rails.public_path.join("uploads/case/avatar/#{record.id}")
    FileUtils.mkdir_p(directory)
    MadeUpPortrait.png.tap do |bytes|
      ['', 'large_avatar_', 'medium_avatar_'].each do |prefix|
        file = directory.join("#{prefix}#{photo_name}")
        File.binwrite(file, bytes)
        portrait_files << file
      end
    end
  end

  def set_viewport(width:, height:, mobile:)
    page.current_window.resize_to(width, height)
    page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride',
                                    width: width, height: height, mobile: mobile, deviceScaleFactor: 1)
  end

  def save_header_evidence(name)
    return unless ENV['CI']

    directory = Rails.root.join('tmp/screenshots/atlas')
    FileUtils.mkdir_p(directory)
    page.save_screenshot(directory.join("#{name}.png").to_s)
  end

  def header_order_script
    <<~JS
      (function () {
        const heading = document.querySelector('.ebwiki-case__heading');
        const portrait = document.querySelector('.ebwiki-case__portrait');
        const share = document.querySelector('.ebwiki-case__share');
        const editors = document.querySelector('.ebwiki-case__editors');
        const name = document.querySelector('.ebwiki-case-name');
        const copyButton = document.querySelector('.ebwiki-case__copy-link');
        const copyLabel = document.querySelector('[data-copy-link-target="label"]');
        const tumblr = document.querySelector('.ssb-tumblr');
        const noPhoto = document.querySelector('.ebwiki-case__no-photo');
        const portraitBox = portrait.getBoundingClientRect();
        const nameBox = name.getBoundingClientRect();
        const noPhotoBox = noPhoto ? noPhoto.getBoundingClientRect() : null;
        const headingBox = heading.getBoundingClientRect();
        return {
          viewportWidth: window.innerWidth,
          portraitBelowHeading: portraitBox.top >= headingBox.bottom - 2,
          headingFollowedByPortrait: heading.nextElementSibling === portrait,
          shareBeforeEditors: share.compareDocumentPosition(editors) & Node.DOCUMENT_POSITION_FOLLOWING,
          editorsBeforePortrait: editors.compareDocumentPosition(portrait) & Node.DOCUMENT_POSITION_FOLLOWING,
          portraitRightOfName: portraitBox.left > nameBox.left + 40,
          portraitWidth: portraitBox.width,
          noPhotoWidth: noPhotoBox ? noPhotoBox.width : null,
          noPhotoHeight: noPhotoBox ? noPhotoBox.height : null,
          copyButtonHeight: copyButton.getBoundingClientRect().height,
          hasTumblr: Boolean(tumblr),
          hasCopyLabel: copyLabel && copyLabel.textContent.trim() === 'Copy link',
          shareHasAriaLive: Boolean(share.querySelector('[aria-live]'))
        };
      })()
    JS
  end

  shared_examples 'case header matches the Atlas spec' do |width:, height:, mobile:, desktop:|
    it 'orders portrait, share and editors correctly' do
      set_viewport(width: width, height: height, mobile: mobile)
      visit case_path(this_case)
      expect(page).to have_css('#case-location-map[data-case-map-state="ready"]', wait: 20)

      order = page.evaluate_script(header_order_script)
      expect(order['viewportWidth']).to eq(width)
      expect(order['headingFollowedByPortrait']).to be(true)
      expect(order['shareBeforeEditors']).to be_positive
      expect(order['editorsBeforePortrait']).to be_positive
      expect(order['hasTumblr']).to be(false)
      expect(order['hasCopyLabel']).to be(true)
      expect(order['shareHasAriaLive']).to be(true)
      expect(order['copyButtonHeight']).to be >= 44

      if desktop
        save_header_evidence('case-header-desktop')
        expect(order['portraitRightOfName']).to be(true)
        expect(order['portraitWidth']).to be_within(12).of(240)
      else
        save_header_evidence('case-header-no-photo-360')
        expect(order['portraitBelowHeading']).to be(true)
        expect(order['noPhotoWidth']).to be >= order['portraitWidth'] - 4
        expect(order['noPhotoHeight']).to be <= 96
        expect(order['noPhotoHeight']).to be >= 56
      end
    end
  end

  # it_behaves_like gives each width its own group, so one width cannot take over the other.
  it_behaves_like 'case header matches the Atlas spec', width: 360, height: 780, mobile: true,
                                                        desktop: false
  it_behaves_like 'case header matches the Atlas spec', width: 1280, height: 900, mobile: false,
                                                        desktop: true

  it 'keeps Unfollow with the follow control and the editor controls in their own row' do
    user = create(:user)
    user.follow(this_case)
    login_as(user, scope: :user)
    set_viewport(width: 1280, height: 900, mobile: false)
    visit case_path(this_case)

    within('.ebwiki-case__actions') { expect(page).to have_button('Unfollow') }
    within('.ebwiki-case__editors') do
      expect(page).to have_button('Edit')
      expect(page).to have_button('History')
      expect(page).to have_link('Find a photo')
      expect(page).to have_no_button('Unfollow')
    end
  ensure
    Warden.test_reset!
  end

  it 'shows a visible "Link copied" label and keeps the aria-live announcement' do
    set_viewport(width: 1280, height: 900, mobile: false)
    visit case_path(this_case)
    expect(page).to have_css('#case-location-map[data-case-map-state="ready"]', wait: 20)

    page.execute_script('navigator.clipboard = { writeText: () => Promise.resolve() }')

    find('.ebwiki-case__copy-link').click
    expect(page).to have_css('[data-copy-link-target="label"]', text: 'Link copied', wait: 2)
    expect(page).to have_css('[data-copy-link-target="status"]', text: 'Link copied', visible: :all)
    save_header_evidence('case-header-copy-link-desktop')

    expect(page).to have_css('[data-copy-link-target="label"]', text: 'Copy link', wait: 5)
  end

  it 'falls back to the no-photo frame when the portrait fails to load' do
    set_viewport(width: 1280, height: 900, mobile: false)
    visit case_path(case_with_portrait)
    expect(page).to have_css('#case-location-map[data-case-map-state="ready"]', wait: 20)
    expect(page).to have_css('.ebwiki-case__portrait-photo')

    page.execute_script(<<~JS)
      document.querySelector('.ebwiki-case__portrait-photo')
        .dispatchEvent(new Event('error'));
    JS

    expect(page).to have_css('.ebwiki-case__portrait-stack--fallback')
    expect(page).to have_content('No photograph on file')
    expect(page).not_to have_css('.ebwiki-case__portrait-photo', visible: :visible)
    save_header_evidence('case-header-portrait-fallback-desktop')
  end

  after do
    portrait_files.each { |file| FileUtils.rm_f(file) }
    portrait_files.clear
    page.driver.browser.execute_cdp('Emulation.clearDeviceMetricsOverride')
  rescue StandardError
    nil
  end
end
