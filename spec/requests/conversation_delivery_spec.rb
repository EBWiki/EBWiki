# frozen_string_literal: true

require 'rails_helper'

# The other conversation specs stub out Mailboxer's email dispatcher. This one
# lets it run, because the dispatcher sets delivery details on the receipt.
RSpec.describe 'Sending a message with email delivery', type: :request do
  let(:sender) { create(:user) }
  let(:recipient) { create(:user) }

  before { sign_in sender }

  it 'sends the message and emails the recipient' do
    post '/conversations', params: {
      conversation: { subject: 'Case update', body: 'New court date', recipients: [recipient.id] }
    }

    conversation = Mailboxer::Conversation.inbox(recipient).last
    expect(response).to redirect_to conversation_path(conversation)
    expect(ActionMailer::Base.deliveries.last.to).to eq([recipient.email])
  end
end
