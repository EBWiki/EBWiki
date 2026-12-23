# frozen_string_literal: true

require 'rails_helper'
require 'tmpdir'
require_relative 'proof_helpers'

RSpec.describe FriendlyPhotos::Proof::Screenshotter do
  it 'runs headless Chrome on the file at the page size' do
    calls = []
    shooter = described_class.new(browser: 'google-chrome', runner: ->(argv) { calls << argv })

    shooter.call(html_path: '/tmp/a/index.html', png_path: '/tmp/out/a.png', width: 1200, height: 800)

    expect(calls.first).to include('google-chrome', '--headless=new', '--virtual-time-budget=20000',
                                   '--window-size=1200,800', '--screenshot=/tmp/out/a.png',
                                   'file:///tmp/a/index.html')
  end

  it 'fails loudly when the browser does' do
    shooter = described_class.new(browser: 'google-chrome', runner: ->(_argv) { false })

    expect { shooter.call(html_path: 'a.html', png_path: 'a.png', width: 1, height: 1) }
      .to raise_error(ArgumentError, /screenshot failed/)
  end

  # End to end with a real browser, where one is installed (CI has Chrome).
  it 'writes a PNG of a real page', if: described_class::BROWSERS.any? { |b| system("command -v #{b} >/dev/null 2>&1") } do
    Dir.mktmpdir do |dir|
      html = File.join(dir, 'index.html')
      File.write(html, '<html><body><h1>Proof</h1></body></html>')
      png = File.join(dir, 'out.png')

      described_class.new.call(html_path: html, png_path: png, width: 400, height: 300)

      expect(File.binread(png, 8)).to eq("\x89PNG\r\n\x1A\n".b)
    end
  end
end
