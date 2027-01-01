# frozen_string_literal: true

# Saves evidence about a rendered page to tmp/screenshots/atlas for pull request review:
#
# * <name>-360.png and <name>-desktop.png, full-page screenshots
# * <name>.json, what page_measurements.js finds at both widths
# * <name>-keyboard.txt, what Tab reaches on the desktop width, in order
#
# Nothing here fails on a finding. The files are for a reviewer to read.
module PageEvidence
  DIRECTORY = 'tmp/screenshots/atlas'
  MEASUREMENTS = File.read(File.join(__dir__, 'page_measurements.js')).freeze
  WIDTHS = {
    '360' => { width: 360, height: 780, mobile: true },
    'desktop' => { width: 1280, height: 900, mobile: false }
  }.freeze
  TALLEST = 8000

  # Opens the page once per width with the block, then saves its evidence. A page that does not
  # render is noted in {#broken_pages} so the other pages are still captured.
  #
  # @param name [String] file name stem
  # @yield visits the page and leaves it ready to capture
  # @return [void]
  def capture(name)
    measurements = WIDTHS.to_h do |suffix, size|
      cdp('Emulation.setDeviceMetricsOverride', **size, deviceScaleFactor: 1)
      yield
      wait_for_fonts
      found = page.evaluate_script("(function () {#{MEASUREMENTS}})()")
      screenshot("#{name}-#{suffix}")
      save_keyboard_pass(name) if suffix == 'desktop'
      [suffix, found]
    end
    write("#{name}.json", JSON.pretty_generate(measurements))
  rescue StandardError, RSpec::Expectations::ExpectationNotMetError => e
    broken_pages << "#{name}: #{e.class}: #{e.message.strip}"
    Capybara.current_session.server&.reset_error!
  ensure
    reset_viewport
  end

  def broken_pages
    @broken_pages ||= []
  end

  private

  def reset_viewport
    cdp('Emulation.clearDeviceMetricsOverride')
  rescue StandardError
    cdp('Emulation.setDeviceMetricsOverride', **WIDTHS.fetch('desktop'), deviceScaleFactor: 1)
  end

  def cdp(command, **params)
    page.driver.browser.execute_cdp(command, **params)
  end

  def wait_for_fonts
    page.evaluate_async_script(
      'const done = arguments[arguments.length - 1]; document.fonts.ready.then(() => done(true));'
    )
  end

  def screenshot(name)
    size = cdp('Page.getLayoutMetrics').fetch('cssContentSize')
    clip = { x: 0, y: 0, scale: 1, width: size['width'], height: [size['height'], TALLEST].min }
    image = cdp('Page.captureScreenshot', format: 'png', captureBeyondViewport: true, clip:)
    write("#{name}.png", Base64.decode64(image.fetch('data')), binary: true)
  end

  # Presses Tab until focus comes back to an element it has already reached.
  def save_keyboard_pass(name)
    lines = []
    200.times do
      page.driver.browser.action.send_keys(:tab).perform
      step = page.evaluate_script(FOCUSED_ELEMENT)
      next if step.nil?
      break if step == 'repeat'

      lines << step
    end
    write("#{name}-keyboard.txt", "#{lines.join("\n")}\n")
  end

  # Describes the focused element: position, size, name and whether a focus ring shows.
  FOCUSED_ELEMENT = <<~JAVASCRIPT
    (function () {
      const element = document.activeElement;
      if (!element || element === document.body) return null;
      if (element.dataset.tabbed) return 'repeat';
      element.dataset.tabbed = 'yes';
      const style = getComputedStyle(element);
      const box = element.getBoundingClientRect();
      const ring = (style.outlineStyle !== 'none' && style.outlineWidth !== '0px')
        ? `outline ${style.outlineWidth} ${style.outlineColor}`
        : (style.boxShadow !== 'none' ? 'shadow' : 'NO RING');
      const shown = box.width > 1 && box.height > 1 && style.visibility === 'visible';
      const name = (element.getAttribute('aria-label') || element.innerText || element.value ||
        element.getAttribute('placeholder') || element.title || element.querySelector('img')?.alt ||
        '').trim().replace(/\\s+/g, ' ').slice(0, 50);
      return [element.tagName.toLowerCase() + (element.id ? '#' + element.id : ''),
        `"${name}"`, `at ${Math.round(box.x)},${Math.round(box.y + window.scrollY)}`,
        `${Math.round(box.width)}x${Math.round(box.height)}`, ring,
        shown ? '' : 'NOT VISIBLE'].join('  ').trim();
    })()
  JAVASCRIPT

  def write(file, content, binary: false)
    path = Rails.root.join(DIRECTORY, file)
    FileUtils.mkdir_p(path.dirname)
    binary ? File.binwrite(path, content) : File.write(path, content)
  end
end
