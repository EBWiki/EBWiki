# frozen_string_literal: true

# Labels for case resource links on the public case page. Badges appear only when the URL
# changed after it was first saved or when a periodic link check marked it unreachable.
module CaseResourceLinks
  UNREACHABLE = 'Removed or unreachable'
  CHANGED = 'Changed since added'

  module_function

  def badge_for(link)
    return UNREACHABLE if unreachable?(link)
    return CHANGED if changed_since_added?(link)

    nil
  end

  def unreachable?(link)
    status = link.read_attribute(:health_status) if link.has_attribute?(:health_status)
    status.to_s == 'unreachable'
  end

  def changed_since_added?(link)
    return false if link.created_at.blank? || link.updated_at.blank?

    link.updated_at > link.created_at + 1.second
  end
end
