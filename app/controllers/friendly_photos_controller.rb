# frozen_string_literal: true

class FriendlyPhotosController < ApplicationController
  before_action :authenticate_user!
  before_action :set_case

  def show
    @search_name = search_name
    @hits = FriendlyPhotoFinder.call(name: @search_name, city: @this_case.city.to_s)
  end

  def create
    hit = FriendlyPhotos::Submission.hit(submission_params)
    outcome = FriendlyPhotos::ApplyCandidate.new.call(hit: hit)
    return refuse(outcome.error) unless outcome.success

    FriendlyPhotoAttacher.new(record: @this_case, hit: hit).call
    redirect_to @this_case, flash: { success: applied_message }
  rescue ActiveRecord::RecordInvalid => e
    refuse(e.record.errors.full_messages.to_sentence)
  end

  private

  def set_case
    @this_case = Case.friendly.find(params[:case_id])
  end

  def search_name
    @this_case.subjects.order(:id).pick(:name).presence || @this_case.title.to_s
  end

  def submission_params
    params.permit(
      :source, :title, :image_url, :page_url, :license, :license_url,
      :author, :description, :likely_mugshot
    )
  end

  def refuse(message)
    redirect_to case_friendly_photo_path(@this_case), flash: { error: message }
  end

  def applied_message
    'Applied the selected profile picture to this case.'
  end
end
