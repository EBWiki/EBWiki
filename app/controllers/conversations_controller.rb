# frozen_string_literal: true

# Controller for conversations of EBWiki messages
class ConversationsController < ApplicationController
  before_action :authenticate_user!

  def show
    @receipts = conversation.receipts_for(current_user)
    # mark conversation as read
    conversation.mark_as_read(current_user)
  end

  def new
    @other_users = other_users
  end

  def create
    receipt = send_new_message
    if receipt.persisted?
      flash[:success] = 'Your message was successfully sent!'
      redirect_to conversation_path(receipt.conversation)
    else
      render_unsent(receipt.notification) # receipt.message stays nil until saved
    end
  end

  def reply
    receipt = send_reply
    if receipt.persisted?
      flash[:notice] = 'Your reply message was successfully sent!'
      redirect_to conversation_path(conversation)
    else
      render_unsent_reply(receipt.notification)
    end
  end

  def trash
    conversation.move_to_trash(current_user)
    redirect_to mailbox_inbox_path
  end

  def untrash
    conversation.untrash(current_user)
    redirect_to mailbox_inbox_path
  end

  def after_sign_up_path_for(resource)
    stored_location_for(resource) || super
  end

  def after_sign_in_path_for(resource)
    stored_location_for(resource) || super
  end

  private

  def other_users
    User.where.not(id: current_user.id).pluck(:name, :id)
  end

  def send_new_message
    recipients = User.where(id: conversation_params[:recipients])
    current_user.send_message(recipients, conversation_params[:body], conversation_params[:subject])
  end

  # Mailboxer untrashes the conversation before it validates the reply,
  # so roll that back when the reply is not saved.
  def send_reply
    receipt = nil
    Mailboxer::Conversation.transaction(requires_new: true) do
      receipt = current_user.reply_to_conversation(conversation, message_params[:body])
      raise ActiveRecord::Rollback unless receipt.persisted?
    end
    receipt
  end

  def render_unsent(message)
    @other_users = other_users
    @draft = conversation_params
    flash.now[:alert] = unsent_errors(message)
    render :new, status: :unprocessable_content
  end

  def render_unsent_reply(message)
    @receipts = conversation.receipts_for(current_user)
    flash.now[:alert] = unsent_errors(message)
    render :show, status: :unprocessable_content
  end

  # Mailboxer puts the subject error on the conversation and reports only
  # "Conversation is invalid" on the message itself.
  def unsent_errors(message)
    errors = message.conversation.errors.full_messages + message.errors.full_messages
    errors.excluding('Conversation is invalid').to_sentence
  end

  def mailbox
    @mailbox ||= current_user.mailbox
  end

  def conversation
    @conversation ||= mailbox.conversations.find(params[:id])
  end

  def conversation_params
    params.expect(conversation: [:subject, :body, { recipients: [] }])
  end

  def message_params
    params.expect(message: %i[body subject])
  end
end
