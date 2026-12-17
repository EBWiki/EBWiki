# frozen_string_literal: true

require 'rails_helper'

RSpec.describe BrowserConsoleErrors do
  def entry(level, message)
    Selenium::WebDriver::LogEntry.new(level, 0, message)
  end

  def messages(*entries)
    described_class.new(entries, local_hosts: %w[localhost 127.0.0.1]).messages
  end

  it 'keeps a script error' do
    error = 'http://127.0.0.1:4000/assets/case_map.js 12:5 Uncaught TypeError: x is undefined'

    expect(messages(entry('SEVERE', error))).to eq([error])
  end

  it 'keeps a failed request to the app itself' do
    failure = 'http://127.0.0.1:4000/assets/missing.png - Failed to load resource: the server responded with a status of 404 (Not Found)'

    expect(messages(entry('SEVERE', failure))).to eq([failure])
  end

  it 'leaves out a request to another site, which the driver blocks on purpose' do
    blocked = 'https://cdn.ckeditor.com/4.5.6/standard/ckeditor.js - Failed to load resource: net::ERR_NAME_NOT_RESOLVED'

    expect(messages(entry('SEVERE', blocked))).to be_empty
  end

  it 'leaves out warnings and information' do
    expect(messages(entry('WARNING', 'deprecated API'), entry('INFO', 'hello'))).to be_empty
  end

  it 'keeps a failed resource whose address cannot be read' do
    odd = 'not a url - Failed to load resource: net::ERR_FAILED'

    expect(messages(entry('SEVERE', odd))).to eq([odd])
  end

  describe '.read' do
    it 'reads the browser log of the page and empties it' do
      logs = instance_double(Selenium::WebDriver::Logs, get: [entry('SEVERE', 'boom')])
      page = double('page', driver: double('driver', browser: double('browser', logs:))) # rubocop:disable RSpec/VerifiedDoubles

      expect(described_class.read(page, local_hosts: ['localhost']).messages).to eq(['boom'])
      expect(logs).to have_received(:get).with(:browser)
    end
  end

  describe '.default_local_hosts' do
    it 'is localhost and the Capybara server host' do
      expect(described_class.default_local_hosts).to include('localhost', Capybara.server_host)
    end
  end
end
