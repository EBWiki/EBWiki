# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Conversations', type: :request do
  let(:user) { create(:user) }
  let(:another_user) { create(:user) }

  before { allow_any_instance_of(Mailboxer::MailDispatcher).to receive(:call) }

  let!(:conversation) { another_user.send_message(user, Faker::Lorem.paragraph, Faker::Lorem.sentence).conversation }

  describe 'GET /conversations/new' do
    context 'when authenticated' do
      before do
        sign_in user
        get '/conversations/new'
      end

      it 'will return status code 200' do
        expect(response).to have_http_status(200)
      end

      it 'will return the list of other users' do
        expect(response.body).to include(another_user.name)
        expect(response.body).not_to include(user.name)
      end
    end

    context 'when not authenticated' do
      before { get '/conversations/new' }

      it 'will return a redirect to the login page' do
        expect(response).to redirect_to new_user_session_path
      end
    end
  end

  describe 'POST /conversations' do
    context 'when authenticated' do
      let!(:conversation_params) do
        {
          subject: Faker::Lorem.paragraph,
          body: Faker::Lorem.sentence,
          recipients: [another_user.id]
        }
      end

      before do
        sign_in user
        post '/conversations', params: { conversation: conversation_params }
      end

      it 'will create a new conversation' do
        expect(Mailboxer::Conversation.inbox(another_user).count).to eq 1
      end

      it 'will return a redirect to the conversation page' do
        expect(response).to redirect_to conversation_path(Mailboxer::Conversation.inbox(another_user).last)
      end
    end

    context 'when the subject is blank' do
      before do
        sign_in user
        post '/conversations',
             params: { conversation: { subject: '', body: 'Typed message body', recipients: [another_user.id] } }
      end

      it 'shows the form again with the error instead of failing' do
        expect(response).to have_http_status(:unprocessable_content)
        expect(response.body).to include(ERB::Util.html_escape("Subject can't be blank"))
      end

      it 'keeps what the sender typed' do
        expect(response.body).to include('Typed message body')
        expect(response.body).to include(%(<option selected="selected" value="#{another_user.id}">))
      end

      it 'sends nothing' do
        expect(Mailboxer::Conversation.inbox(another_user).count).to eq 0
      end
    end

    context 'when the body is blank' do
      before do
        sign_in user
        post '/conversations',
             params: { conversation: { subject: 'Typed subject', body: '', recipients: [another_user.id] } }
      end

      it 'shows the form again with the error instead of failing' do
        expect(response).to have_http_status(:unprocessable_content)
        expect(response.body).to include(ERB::Util.html_escape("Body can't be blank"))
        expect(response.body).to include('value="Typed subject"')
      end
    end

    context 'when not authenticated' do
      before { post '/conversations' }

      it 'will return a redirect to the login page' do
        expect(response).to redirect_to new_user_session_path
      end
    end
  end

  describe 'GET /conversations/:id' do
    context 'when authenticated' do
      before do
        sign_in user
        get "/conversations/#{conversation.id}"
      end

      it 'will return status code 200' do
        expect(response).to have_http_status(200)
      end

      it 'will return the conversation' do
        expect(response.body).to include(conversation.subject)
      end
    end

    context 'when not authenticated' do
      before { get "/conversations/#{conversation.id}" }

      it 'will return a redirect to the login page' do
        expect(response).to redirect_to new_user_session_path
      end
    end
  end

  describe 'POST /conversations/:id/reply' do
    context 'when authenticated' do
      before do
        sign_in user
        post "/conversations/#{conversation.id}/reply", params: { message: { body: Faker::Lorem.sentence } }
      end

      it 'will reply to conversation' do
        expect(conversation.count_messages).to eq 2
      end

      it 'will return a redirect to the conversation page' do
        expect(response).to redirect_to conversation_path(conversation)
      end
    end

    context 'when the reply is blank' do
      before do
        sign_in user
        post "/conversations/#{conversation.id}/reply", params: { message: { body: '' } }
      end

      it 'shows the conversation again with the error' do
        expect(response).to have_http_status(:unprocessable_content)
        expect(response.body).to include(ERB::Util.html_escape("Body can't be blank"))
        expect(response.body).to include(conversation.subject)
      end

      it 'does not say the reply was sent' do
        expect(flash[:notice]).to be_nil
        expect(response.body).not_to include('Your reply message was successfully sent!')
      end

      it 'adds no message' do
        expect(conversation.reload.count_messages).to eq 1
      end
    end

    context 'when the reply is blank and the conversation is in the trash' do
      before do
        conversation.move_to_trash(user)
        sign_in user
        post "/conversations/#{conversation.id}/reply", params: { message: { body: '   ' } }
      end

      it 'leaves the conversation in the trash' do
        expect(response).to have_http_status(:unprocessable_content)
        expect(conversation.reload.is_trashed?(user)).to eq true
      end
    end

    # The rollback above must only undo replies that were not saved. A valid
    # reply to a trashed conversation still sends once and untrashes it.
    context 'when the reply is valid and the conversation is in the trash' do
      before do
        conversation.move_to_trash(user)
        sign_in user
        post "/conversations/#{conversation.id}/reply", params: { message: { body: 'Still here, replying.' } }
      end

      it 'saves exactly one reply' do
        expect(conversation.reload.count_messages).to eq 2
        expect(conversation.messages.where(body: 'Still here, replying.').count).to eq 1
      end

      it 'says the reply was sent and returns to the conversation' do
        expect(flash[:notice]).to eq 'Your reply message was successfully sent!'
        expect(response).to redirect_to conversation_path(conversation)
      end

      it 'takes the conversation out of the trash, as before' do
        expect(conversation.reload.is_trashed?(user)).to eq false
      end
    end

    context 'when not authenticated' do
      before { post "/conversations/#{conversation.id}/reply" }

      it 'will return a redirect to the login page' do
        expect(response).to redirect_to new_user_session_path
      end
    end
  end

  describe 'POST /conversations/:id/trash' do
    context 'when authenticated' do
      before do
        sign_in user
        post "/conversations/#{conversation.id}/trash"
      end

      it 'will trash the conversation' do
        expect(conversation.is_trashed?(user)).to eq true
      end

      it 'will return a redirect to the mailbox inbox page' do
        expect(response).to redirect_to mailbox_inbox_path
      end
    end

    context 'when not authenticated' do
      before { post "/conversations/#{conversation.id}/trash" }

      it 'will return a redirect to the login page' do
        expect(response).to redirect_to new_user_session_path
      end
    end
  end

  describe 'POST /conversations/:id/untrash' do
    context 'when authenticated' do
      before do
        conversation.move_to_trash(user)
        sign_in user
        post "/conversations/#{conversation.id}/untrash"
      end

      it 'will untrash the conversation' do
        expect(conversation.is_trashed?(user)).to eq false
      end

      it 'will return a redirect to the mailbox inbox page' do
        expect(response).to redirect_to mailbox_inbox_path
      end
    end

    context 'when not authenticated' do
      before { post "/conversations/#{conversation.id}/untrash" }

      it 'will return a redirect to the login page' do
        expect(response).to redirect_to new_user_session_path
      end
    end
  end
end
