# frozen_string_literal: true

# Makes a comment or follow on a case check, inside its own save, that the case still
# exists. It takes a FOR KEY SHARE lock on the case row, which waits while a delete
# holds the row (shooting_records:delete_untouched) and doesn't block ordinary case
# edits. Without it, a request that loaded the case just before a delete could save
# a row pointing at a case that no longer exists.
module LocksParentCase
  extend ActiveSupport::Concern

  class_methods do
    def locks_parent_case(association)
      reflection = reflect_on_association(association)
      before_create do
        lock_parent_case(self[reflection.foreign_type], self[reflection.foreign_key])
      end
    end
  end

  private

  def lock_parent_case(parent_type, parent_id)
    return unless parent_type == 'Case' && parent_id
    return if Case.where(id: parent_id).lock('FOR KEY SHARE').pluck(:id).any?

    errors.add(:base, 'The case no longer exists.')
    throw :abort
  end
end
