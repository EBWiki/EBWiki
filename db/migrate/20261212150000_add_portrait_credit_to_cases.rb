# frozen_string_literal: true

# Credit for a reviewed portrait reused from Wikimedia Commons or Openverse:
# the creator, the source page and the license, shown under the photo.
class AddPortraitCreditToCases < ActiveRecord::Migration[8.1]
  def change
    change_table :cases, bulk: true do |t|
      t.string :portrait_creator
      t.string :portrait_source_url
      t.string :portrait_license
      t.string :portrait_license_url
    end
  end
end
