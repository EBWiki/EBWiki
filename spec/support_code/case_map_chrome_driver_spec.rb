# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CaseMapChromeDriver do
  let(:app) { ->(_env) { [200, {}, []] } }

  before do
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with('MAP_EVIDENCE_HOSTS', '').and_return('')
  end

  def chrome_options(path)
    described_class.build(app, locator: instance_double(ChromeLocator, path:)).options[:options]
  end

  describe '.build' do
    it 'starts the Chrome binary the locator found' do
      expect(chrome_options('/opt/chrome/chrome').binary).to eq('/opt/chrome/chrome')
    end

    it 'leaves the binary to Selenium when the locator found none' do
      expect(chrome_options(nil).binary).to be_nil
    end

    it 'runs headless at the size the map specs expect' do
      expect(chrome_options(nil).args).to include('--headless', '--window-size=1280,800')
    end

    it 'keeps every browser console message, so specs can check for script errors' do
      expect(chrome_options(nil).logging_prefs).to eq(browser: 'ALL')
    end

    it 'resolves no host but localhost and the Capybara server, so pages cannot load from other sites' do
      expect(chrome_options(nil).args)
        .to include("--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE localhost, EXCLUDE #{Capybara.server_host}")
    end

    it 'passes the map hosts named in MAP_EVIDENCE_HOSTS on to Chrome' do
      allow(ENV).to receive(:fetch).with('MAP_EVIDENCE_HOSTS', '').and_return('a.example,b.example')

      expect(chrome_options(nil).args.grep(/host-resolver-rules/).first)
        .to end_with('EXCLUDE a.example, EXCLUDE b.example')
    end
  end

  describe '.local_only_host_rules' do
    it 'excludes the address the Capybara server listens on' do
      expect(described_class.local_only_host_rules(server_host: '127.0.0.1'))
        .to eq('MAP * ~NOTFOUND, EXCLUDE localhost, EXCLUDE 127.0.0.1')
    end

    it 'also excludes the map hosts a screenshot run asks for' do
      expect(described_class.local_only_host_rules(server_host: 'localhost', also: ['tiles.example']))
        .to eq('MAP * ~NOTFOUND, EXCLUDE localhost, EXCLUDE tiles.example')
    end

    it 'lists localhost once when the server listens there' do
      expect(described_class.local_only_host_rules(server_host: 'localhost'))
        .to eq('MAP * ~NOTFOUND, EXCLUDE localhost')
    end
  end

  describe '.register' do
    it 'registers the driver under its own name' do
      expect(Capybara.drivers[described_class::NAME].call(app)).to be_a(described_class)
    end
  end

  describe 'the storage reset' do
    subject(:driver) { described_class.build(app, locator: instance_double(ChromeLocator, path: nil)) }

    let(:browser) { double('browser', browser: :chrome, execute_cdp: nil) } # rubocop:disable RSpec/VerifiedDoubles
    let(:bridge) { double('bridge', log: nil, commands: true) } # rubocop:disable RSpec/VerifiedDoubles

    before do
      driver.instance_variable_set(:@browser, browser)
      allow(driver).to receive(:bridge).and_return(bridge)
      allow(CapybaraChromeStorageReset).to receive(:server_origins).and_return(['http://127.0.0.1:4000'])
      driver.send(:specialize_driver)
    end

    it 'leaves the shared Chrome driver unpatched' do
      expect(Capybara::Selenium::Driver::ChromeDriver.ancestors).not_to include(CapybaraChromeStorageReset)
      expect(Capybara::Selenium::Driver.new(app).singleton_class.ancestors)
        .not_to include(CapybaraChromeStorageReset)
    end

    it 'adds the fix after Capybara\'s Chrome support, so the fix runs first' do
      ancestors = driver.singleton_class.ancestors

      expect(ancestors.index(CapybaraChromeStorageReset))
        .to be < ancestors.index(Capybara::Selenium::Driver::ChromeDriver)
    end

    it 'replaces the wildcard storage clear with cookies and each server origin' do
      driver.execute_cdp('Storage.clearDataForOrigin', origin: '*', storageTypes: 'all')

      expect(browser).to have_received(:execute_cdp).with('Network.clearBrowserCookies').ordered
      expect(browser).to have_received(:execute_cdp)
        .with('Storage.clearDataForOrigin', origin: 'http://127.0.0.1:4000', storageTypes: 'all').ordered
    end

    it 'passes every other command through unchanged' do
      driver.execute_cdp('Network.enable', maxTotalBufferSize: 1)

      expect(browser).to have_received(:execute_cdp).with('Network.enable', maxTotalBufferSize: 1).once
    end
  end

  describe 'CapybaraChromeStorageReset.needed?' do
    it 'is true up to Capybara 3.40.0 and false after, so an upgrade drops the fix' do
      expect(CapybaraChromeStorageReset.needed?('3.40.0')).to be(true)
      expect(CapybaraChromeStorageReset.needed?('3.40.1')).to be(false)
    end
  end
end
