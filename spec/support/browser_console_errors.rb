# frozen_string_literal: true

require 'uri'

# The errors a page wrote to the browser console, without the failures the specs cause on purpose.
#
# CaseMapChromeDriver resolves no host but the Capybara server, so every request to another site
# fails at once. Chrome logs each one as a failed resource. Those are expected (the layouts load
# a Google tag from another site) and are left out. Anything else at the SEVERE level, such as a
# script error or a failed request to the app itself, is kept.
#
# @example
#   expect(BrowserConsoleErrors.read(page).messages).to be_empty
class BrowserConsoleErrors
  ERROR_LEVEL = 'SEVERE'
  # Chrome writes a failed request as "<url> - Failed to load resource: <reason>".
  FAILED_RESOURCE = /\A(?<url>\S+) - Failed to load resource:/

  # Reads and empties the console log of the page's browser.
  #
  # @param page [Capybara::Session] a session driven by CaseMapChromeDriver
  # @param local_hosts [Array<String>] hosts the app is served from
  # @return [BrowserConsoleErrors]
  def self.read(page, local_hosts: default_local_hosts)
    new(page.driver.browser.logs.get(:browser), local_hosts:)
  end

  # @return [Array<String>] the hosts CaseMapChromeDriver lets Chrome resolve
  def self.default_local_hosts
    ['localhost', Capybara.server_host].uniq
  end

  # @param entries [Array<#level, #message>] browser log entries
  # @param local_hosts [Array<String>]
  def initialize(entries, local_hosts:)
    @entries = entries
    @local_hosts = local_hosts
  end

  # @return [Array<String>] the message of each error that shows the page itself broke
  def messages
    @entries.select { |entry| entry.level == ERROR_LEVEL && !off_site_failure?(entry.message) }
            .map(&:message)
  end

  private

  def off_site_failure?(message)
    match = FAILED_RESOURCE.match(message)
    return false unless match

    host = host_of(match[:url])
    !host.nil? && !@local_hosts.include?(host)
  end

  def host_of(url)
    URI.parse(url).host
  rescue URI::InvalidURIError
    nil
  end
end
