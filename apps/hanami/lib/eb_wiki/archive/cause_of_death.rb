# frozen_string_literal: true

module EbWiki
  module Archive
    module CauseOfDeath
      LABELS = {
        "beating" => "Beating",
        "bombing" => "Bombing",
        "chemical_agents_or_weapons" => "Chemical agents or weapons",
        "choking" => "Choking",
        "drowning" => "Drowning",
        "medical neglect" => "Medical neglect",
        "response to medical emergency" => "Response to medical emergency",
        "shooting" => "Shooting",
        "stabbing" => "Stabbing",
        "suicide" => "Suicide",
        "taser" => "Taser",
        "vehicular" => "Vehicular"
      }.freeze

      def self.label(value)
        key = value.to_s
        return if key.empty?

        LABELS.fetch(key) { key.tr("_", " ") }
      end
    end
  end
end
