# frozen_string_literal: true

# Loads EBWiki::* helpers from lib/ebwiki (Zeitwerk cannot nest them under EBWiki::Application).
ebwiki_lib = Rails.root.join('lib/ebwiki')
Dir[ebwiki_lib.join('**', '*.rb')].each { |path| require path }
