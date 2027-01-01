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

  it 'strips pasted images before insertion so Undo restores the earlier text' do
    visit "/cases/#{this_case.slug}/edit"
    expect(page).to have_css("trix-editor[input='case_overview'] div", text: 'Original overview')

    page.execute_script(<<~JS)
      const editor = document.querySelector("trix-editor[input='case_overview']");
      editor.focus();
      editor.editor.setSelectedRange(editor.editor.getDocument().getLength() - 1);
      const dt = new DataTransfer();
      dt.setData('text/html', '<p> Pasted words <img src="https://example.com/new.png"></p>');
      dt.setData('text/plain', ' Pasted words');
      editor.dispatchEvent(new InputEvent('beforeinput', {
        inputType: 'insertFromPaste',
        dataTransfer: dt,
        bubbles: true,
        cancelable: true
      }));
    JS

    expect(page).to have_css("trix-editor[input='case_overview']", text: 'Original overview')
    expect(page).to have_css("trix-editor[input='case_overview']", text: 'Pasted words')
    expect(page).to have_no_css("trix-editor[input='case_overview'] img")

    toolbar_id = find("trix-editor[input='case_overview']")[:toolbar]
    find("trix-toolbar##{toolbar_id} .trix-button--icon-undo").click

    expect(page).to have_css("trix-editor[input='case_overview']", text: 'Original overview')
    expect(page).to have_no_css("trix-editor[input='case_overview']", text: 'Pasted words')
  end

  it 'keeps the selected text when the clipboard holds only an image' do
    visit "/cases/#{this_case.slug}/edit"
    expect(page).to have_css("trix-editor[input='case_overview'] div", text: 'Original overview')

    page.execute_script(<<~JS)
      const editor = document.querySelector("trix-editor[input='case_overview']");
      editor.focus();
      editor.editor.setSelectedRange([0, editor.editor.getDocument().getLength() - 1]);
      const dt = new DataTransfer();
      dt.setData('text/html', '<img src="https://example.com/new.png">');
      editor.dispatchEvent(new InputEvent('beforeinput', {
        inputType: 'insertFromPaste',
        dataTransfer: dt,
        bubbles: true,
        cancelable: true
      }));
    JS
    save_case

    expect(Nokogiri::HTML.fragment(this_case.overview).text).to eq('Original overview')
  end

  it 'inserts copied text once when a picture of it rides along' do
    visit "/cases/#{this_case.slug}/edit"
    expect(page).to have_css("trix-editor[input='case_overview'] div", text: 'Original overview')

    page.execute_script(<<~JS)
      const editor = document.querySelector("trix-editor[input='case_overview']");
      editor.focus();
      editor.editor.setSelectedRange([0, editor.editor.getDocument().getLength() - 1]);
      const dt = new DataTransfer();
      dt.setData('text/html', '<table><tr><td>Cell words</td></tr></table>');
      dt.setData('text/plain', 'Cell words');
      dt.items.add(new File(['preview'], 'preview.png', { type: 'image/png' }));
      const paste = new ClipboardEvent('paste', { clipboardData: dt, bubbles: true, cancelable: true });
      if (editor.dispatchEvent(paste)) {
        editor.dispatchEvent(new InputEvent('beforeinput', {
          inputType: 'insertFromPaste', dataTransfer: dt, bubbles: true, cancelable: true
        }));
      }
    JS

    editor = find("trix-editor[input='case_overview']")
    expect(editor).to have_text('Cell words')
    expect(editor.text.strip).to eq('Cell words')

    find("trix-toolbar##{editor[:toolbar]} .trix-button--icon-undo").click

    expect(editor).to have_text('Original overview')
    expect(editor).to have_no_text('Cell words')
  end

  def toolbar_metrics_on_phone(path)
    page.driver.browser.execute_cdp(
      'Emulation.setDeviceMetricsOverride',
      width: 390, height: 844, deviceScaleFactor: 1, mobile: true
    )
    visit path
    expect(page).to have_css('trix-toolbar .trix-button--icon-redo', count: 3)

    page.evaluate_script(<<~JS)
      Array.from(document.querySelectorAll('trix-toolbar')).map((toolbar) => {
        const row = toolbar.querySelector('.trix-button-row');
        const rowBox = row.getBoundingClientRect();
        const buttons = Array.from(row.querySelectorAll('.trix-button'))
          .filter((button) => !button.closest('.trix-button-group--file-tools'));
        const hidden = buttons.filter((button) => {
          const box = button.getBoundingClientRect();
          return box.width <= 0 || box.height <= 0;
        }).map((button) => button.className);
        const outside = buttons.filter((button) => {
          const box = button.getBoundingClientRect();
          return box.left < rowBox.left - 1 || box.right > rowBox.right + 1;
        }).map((button) => button.className);
        return {
          buttonCount: buttons.length,
          fileTools: getComputedStyle(
            toolbar.querySelector('.trix-button-group--file-tools')
          ).display,
          hidden: hidden,
          overflow: row.scrollWidth - row.clientWidth,
          outside: outside
        };
      })
    JS
  ensure
    page.driver.browser.execute_cdp('Emulation.clearDeviceMetricsOverride')
  end

  # trix.css loads after application.css, so the hide rule for the attach button
  # must outrank its display: flex on every button group.
  it 'hides the attach button and fits every toolbar button on a phone' do
    ["/cases/#{this_case.slug}/edit", '/cases/new'].each do |form_path|
      toolbars = toolbar_metrics_on_phone(form_path)
      expect(toolbars.size).to eq(3)
      toolbars.each do |toolbar|
        expect(toolbar['buttonCount']).to be >= 13
        expect(toolbar['fileTools']).to eq('none')
        expect(toolbar['hidden']).to be_empty
        expect(toolbar['overflow']).to be <= 1
        expect(toolbar['outside']).to be_empty
      end
    end
  end

  it 'loads the case form without script errors in the browser console' do
    visit "/cases/#{this_case.slug}/edit"

    expect(page).to have_css("trix-editor[input='case_overview'] div", text: 'Original overview')
    expect(BrowserConsoleErrors.read(page).messages).to be_empty
  end

  # Types into the overview after Trix has built the editor and before it has sent
  # trix-initialize, which is when a fast person could first type.
  let(:early_edit_script) do
    <<~JS
      document.addEventListener('trix-initialize', function (event) {
        if (event.target.getAttribute('input') === 'case_overview') window.overviewReady = true;
      });
      document.addEventListener('trix-before-initialize', function (event) {
        var element = event.target;
        if (element.getAttribute('input') !== 'case_overview') return;
        // This listener is added before the app's, so one microtask would run before the
        // app records the field. A second one runs after it and still before the next
        // frame, which is when Trix sends trix-initialize. A timer can lose that race.
        queueMicrotask(function () {
          queueMicrotask(function () {
            window.editedEarly = !window.overviewReady;
            element.editor.setSelectedRange(element.editor.getDocument().getLength() - 1);
            element.editor.insertString(' early words');
          });
        });
      });
    JS
  end

  def on_every_page(script)
    browser = page.driver.browser
    added = browser.execute_cdp('Page.addScriptToEvaluateOnNewDocument', source: script)
    yield
  ensure
    if added
      browser.execute_cdp('Page.removeScriptToEvaluateOnNewDocument',
                          identifier: added['identifier'])
    end
  end

  it 'keeps words typed before the editor has finished starting' do
    on_every_page(early_edit_script) do
      visit "/cases/#{this_case.slug}/edit"
      expect(page).to have_css("trix-editor[input='case_overview']", text: 'early words')
      expect(page.evaluate_script('window.editedEarly')).to be(true)
      save_case
    end

    expect(this_case.overview).to include('Original overview early words')
    expect(this_case.litigation).to eq('<p>Original litigation</p>')
  end

  describe 'preserving legacy HTML in untouched rich-text fields' do
    let(:legacy_overview) { '<h2>Overview heading</h2><p>Overview text<sup>1</sup></p><hr>' }
    let(:legacy_litigation) { '<h2>Litigation heading</h2><p>Litigation text<sup>2</sup></p><hr>' }
    let(:legacy_community) do
      "<h2>Community heading</h2>\n<p>Community text<sup>3</sup>\nsecond line</p>\n<hr>"
    end
    let!(:legacy_case) do
      create(:case, title: 'Legacy markup case',
                    overview: legacy_overview,
                    litigation: legacy_litigation,
                    community_action: legacy_community)
    end

    def save_legacy_case
      fill_in 'case_summary', with: 'Saved in legacy preservation check'
      click_button 'Update Case'
      expect(page).to have_content('Case was updated!')
      legacy_case.reload
    end

    it 'preserves stored and rendered legacy markup across all three fields on an unrelated edit' do
      visit "/cases/#{legacy_case.slug}/edit"
      expect(page).to have_css("trix-editor[input='case_overview']", text: 'Overview text')

      fill_in 'case_title', with: 'Legacy markup case renamed'
      save_legacy_case

      expect(legacy_case.title).to eq('Legacy markup case renamed')
      expect(legacy_case.overview).to eq(legacy_overview)
      expect(legacy_case.litigation).to eq(legacy_litigation)
      expect(legacy_case.community_action).to eq(legacy_community)

      visit "/cases/#{legacy_case.slug}"
      expect(page).to have_css('.case-rich-text h2', text: 'Overview heading')
      expect(page).to have_css('.case-rich-text sup', text: '1')
      expect(page).to have_css('.case-rich-text h2', text: 'Litigation heading')
      expect(page).to have_css('.case-rich-text sup', text: '2')
      expect(page).to have_css('.case-rich-text h2', text: 'Community heading')
      expect(page).to have_css('.case-rich-text sup', text: '3')
      expect(page).to have_css('.case-rich-text hr', count: 3)
    end

    it 'keeps a stored image without sizes as it was once the picture has loaded' do
      stored = '<p>Photo</p><p><img src="/favicon.ico"></p>'
      legacy_case.update_column(:overview, stored)

      visit "/cases/#{legacy_case.slug}/edit"
      expect(page).to have_css("trix-editor[input='case_overview'] img[width]")
      save_legacy_case

      expect(legacy_case.overview).to eq(stored)
    end

    it 'preserves untouched fields verbatim when editing only one rich-text section' do
      visit "/cases/#{legacy_case.slug}/edit"
      expect(page).to have_css("trix-editor[input='case_overview']", text: 'Overview text')

      type_into('case_overview', ' updated')
      save_legacy_case

      expect(legacy_case.overview).to include('updated')
      expect(legacy_case.litigation).to eq(legacy_litigation)
      expect(legacy_case.community_action).to eq(legacy_community)

      visit "/cases/#{legacy_case.slug}"
      expect(page).to have_css('.case-rich-text', text: 'updated')
      expect(page).to have_css('.case-rich-text h2', text: 'Litigation heading')
      expect(page).to have_css('.case-rich-text sup', text: '2')
      expect(page).to have_css('.case-rich-text h2', text: 'Community heading')
      expect(page).to have_css('.case-rich-text sup', text: '3')
      expect(page).to have_css('.case-rich-text hr', count: 2)
    end
  end
end
