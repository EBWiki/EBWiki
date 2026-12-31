# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ChromeLocator do
  def locator(env, present)
    described_class.new(env:, executable: ->(path) { present.include?(path) })
  end

  it 'finds Chrome on PATH' do
    expect(locator({ 'PATH' => '/usr/bin' }, ['/usr/bin/google-chrome']).path).to eq('/usr/bin/google-chrome')
  end

  it 'finds chrome.exe on a Windows PATH through PATHEXT' do
    found = locator({ 'PATH' => '/tools', 'PATHEXT' => '.COM;.EXE' }, ['/tools/chrome.EXE'])

    expect(found.path).to eq('/tools/chrome.EXE')
  end

  it 'finds the default macOS install when PATH has no Chrome' do
    app = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'

    expect(locator({ 'PATH' => '/usr/bin' }, [app]).path).to eq(app)
  end

  it 'finds the default Windows install when PATH has no Chrome' do
    install = 'C:/Program Files/Google/Chrome/Application/chrome.exe'

    expect(locator({ 'ProgramFiles' => 'C:/Program Files' }, [install]).path).to eq(install)
  end

  it 'reports Chrome missing when no known location has it' do
    expect(locator({ 'PATH' => '/usr/bin' }, []).available?).to be(false)
  end
end
