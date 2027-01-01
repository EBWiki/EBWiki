# frozen_string_literal: true

module FriendlyPhotos
  module Proof
    # Takes a full-page screenshot of a local HTML file with headless
    # Chrome. runner: callable(argv) returning true on success, injectable
    # for tests; the default runs the command with Kernel#system.
    class Screenshotter
      BROWSERS = %w[google-chrome chromium chromium-browser].freeze
      # Milliseconds of page time Chrome lets pass before the screenshot, so
      # very large photos finish drawing instead of showing half done.
      WAIT_MS = 20_000

      def initialize(browser: nil, runner: ->(argv) { system(*argv) })
        @browser = browser || BROWSERS.find { |name| on_path?(name) } || BROWSERS.first
        @runner = runner
      end

      def call(html_path:, png_path:, width:, height:)
        argv = [@browser, '--headless=new', '--disable-gpu', '--no-sandbox', '--hide-scrollbars',
                '--allow-file-access-from-files', "--virtual-time-budget=#{WAIT_MS}",
                "--window-size=#{width},#{height}",
                "--screenshot=#{File.expand_path(png_path)}",
                "file://#{File.expand_path(html_path)}"]
        @runner.call(argv) || raise(ArgumentError, "screenshot failed for #{html_path}")
      end

      private

      def on_path?(name)
        ENV.fetch('PATH', '').split(File::PATH_SEPARATOR).any? do |dir|
          File.executable?(File.join(dir, name))
        end
      end
    end
  end
end
