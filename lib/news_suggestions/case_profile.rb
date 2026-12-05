# frozen_string_literal: true

module NewsSuggestions
  # The facts about a case that an article has to match: who, where, when,
  # which agencies, and which sources the case already cites.
  CaseProfile = Data.define(:case_id, :names, :city, :state_name, :incident_date,
                            :agency_names, :linked_url_keys) do
    def self.from_case(kase)
      new(
        case_id: kase.id,
        names: names_for(kase),
        city: kase.city.to_s.strip,
        state_name: kase.state.try(:name).to_s.strip,
        incident_date: kase.date,
        agency_names: clean(kase.agencies.map(&:name)),
        linked_url_keys: link_keys(kase)
      )
    end

    def self.link_keys(kase)
      kase.links.filter_map { |link| UrlKey.call(link.url) }.uniq
    end

    # The victims' names, or the case title when no subject is recorded.
    def self.names_for(kase)
      names = clean(kase.subjects.map(&:name))
      names.empty? ? clean([kase.title]) : names
    end

    def self.clean(values)
      values.map { |value| value.to_s.squish }.compact_blank.uniq
    end

    def already_linked?(url)
      key = UrlKey.call(url)
      key.nil? || linked_url_keys.include?(key)
    end
  end
end
