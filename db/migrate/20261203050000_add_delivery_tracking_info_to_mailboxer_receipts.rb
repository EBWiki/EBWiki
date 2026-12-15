# frozen_string_literal: true

# Mailboxer 0.15 sets delivery_method and message_id on each receipt when it
# emails a message. Its own migration for these columns was never added here.
class AddDeliveryTrackingInfoToMailboxerReceipts < ActiveRecord::Migration[8.1]
  def change
    change_table :mailboxer_receipts, bulk: true do |t|
      t.boolean :is_delivered, default: false
      t.string :delivery_method
      t.string :message_id
    end
  end
end
