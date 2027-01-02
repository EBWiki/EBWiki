# frozen_string_literal: true

EBWiki::CarrierWaveR2AclInstall.apply!

CarrierWave.configure do |config|
  EBWiki::CarrierWaveStorage.apply!(config)
end
