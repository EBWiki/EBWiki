# frozen_string_literal: true

# Finds a Chrome or Chromium binary, so browser specs can skip on machines without one.
#
# It looks where each platform installs Chrome: the names on PATH (with Windows' PATHEXT
# extensions), the default macOS application bundles and the default Windows install folders.
# Everything it reads is passed in, so it can be tested without touching the real machine.
#
# @example
#   ChromeLocator.new.available? # => true
class ChromeLocator
  BINARY_NAMES = %w[google-chrome google-chrome-stable chromium chromium-browser chrome].freeze
  MACOS_PATHS = [
    '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
    '/Applications/Chromium.app/Contents/MacOS/Chromium'
  ].freeze
  WINDOWS_FOLDERS = %w[ProgramFiles ProgramFiles(x86) LOCALAPPDATA].freeze
  WINDOWS_SUFFIXES = ['Google/Chrome/Application/chrome.exe', 'Chromium/Application/chrome.exe'].freeze

  # @param env [#[]] where to read PATH, PATHEXT and the Windows folder variables
  # @param executable [#call] answers whether a path is an executable file
  def initialize(env: ENV, executable: ->(path) { File.file?(path) && File.executable?(path) })
    @env = env
    @executable = executable
  end

  # @return [Boolean] true when any known Chrome location holds an executable
  def available?
    !path.nil?
  end

  # @return [String, nil] the first Chrome binary found, or nil
  def path
    candidates.find { |candidate| @executable.call(candidate) }
  end

  private

  def candidates
    on_path + MACOS_PATHS + windows_installs
  end

  def on_path
    folders = @env['PATH'].to_s.split(File::PATH_SEPARATOR).reject(&:empty?)
    extensions = [''] + @env['PATHEXT'].to_s.split(';').reject(&:empty?)
    folders.product(BINARY_NAMES, extensions).map do |folder, name, extension|
      File.join(folder, "#{name}#{extension}")
    end
  end

  def windows_installs
    WINDOWS_FOLDERS.filter_map { |variable| @env[variable].presence }
                   .product(WINDOWS_SUFFIXES)
                   .map { |folder, suffix| File.join(folder, suffix) }
  end
end
