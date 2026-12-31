# frozen_string_literal: true

class FriendlyPhotosController < ApplicationController
  before_action :authenticate_user!
  before_action :set_case

  def show
    @search_name = search_name
    # A withheld photo could come back as a result, and nothing could be
    # applied anyway, so the sources are not searched.
    @hits = @this_case.photo_withheld? ? [] : find_hits
  end

  def create
    hit = verified_hit
    error = rejection(hit)
    return refuse(error) if error

    FriendlyPhotoAttacher.new(record: @this_case, hit: hit).call
    redirect_to @this_case, flash: { success: applied_message }
  rescue FriendlyPhotoAttacher::Rejected => e
    refuse(e.message)
  rescue ActiveRecord::RecordInvalid => e
    refuse(e.record.errors.full_messages.to_sentence)
  end

  private

  def set_case
    @this_case = Case.friendly.find(params[:case_id])
  end

  def find_hits
    FriendlyPhotoFinder.call(name: @search_name, city: @this_case.city.to_s)
  end

  def search_name
    FriendlyPhotoReviewList.search_name(@this_case)
  end

  def verified_hit
    values = FriendlyPhotoCandidateSigner.for(@this_case).read(params[:candidate])
    FriendlyPhotos::Submission.hit(values) if values
  end

  def rejection(hit)
    return unverified_message if hit.nil?

    FriendlyPhotos::ApplyCandidate.new.call(hit: hit, record: @this_case).error
  end

  def unverified_message
    'That photo choice has expired or was changed. Pick the photo again from this list.'
  end

  def refuse(message)
    redirect_to case_friendly_photo_path(@this_case), flash: { error: message }
  end

  def applied_message
    'Applied the selected profile picture to this case.'
  end
end
