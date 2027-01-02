# frozen_string_literal: true

require Rails.root.join('lib/ebwiki/carrier_wave_storage')

CarrierWave.configure do |config|
  EBWiki::CarrierWaveStorage.apply!(config)
end
