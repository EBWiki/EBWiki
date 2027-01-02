# frozen_string_literal: true

CarrierWave.configure do |config|
  EBWiki::CarrierWaveStorage.apply!(config)
end
