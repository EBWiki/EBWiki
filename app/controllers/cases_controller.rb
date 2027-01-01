# frozen_string_literal: true

# Cases controller
class CasesController < ApplicationController # rubocop:todo Metrics/ClassLength
  before_action :authenticate_user!, except: %i[index show history followers]
  before_action :set_instance_vars, only: %i[edit new create]

  def index
    page_size = 12
    @total_cases = Case.count
    @recently_updated_cases = Case.sorted_by_update 10
    @cases = Case.order(date: :desc).includes(:state, :subjects).page(params[:page]).per(page_size)
  end

  # rubocop:disable Metrics/AbcSize
  def show
    eager_load_case = Case.includes(:comments, :subjects, :links)
    @this_case = eager_load_case.order('links.created_at DESC').friendly.find(params[:id])
    @comments = @this_case.comments
    @comment = Comment.new
    @subjects = @this_case.subjects
    @follow_id = current_user.follows.find_by(followable_id: @this_case.id) if user_signed_in?
    # Check to make sure all required elements are here
    if @this_case.blank? # rubocop:todo Style/GuardClause
      flash[:error] = 'There was an error showing this case. Please try again later'
      redirect_to root_path
    end
  end

  def new
    @this_case = Case.new
    @this_case.agencies.build
    @this_case.links.build
  end

  def edit
    @this_case = Case.friendly.find(params[:id])
    @this_case.links.build
  end
  # rubocop:enable Metrics/AbcSize

  def create
    @this_case = Case.new(case_params)
    if @this_case.save
      current_user.follow(@this_case)
      flash[:success] = 'Case was created!'
      redirect_to @this_case
    else
      set_instance_vars
      render 'new'
    end
  end

  def followers
    @this_case = Case.friendly.find(params[:case_slug])
  end

  # rubocop:todo-next Metrics/MethodLength
  def update
    @this_case = Case.find(params[:id])
    @this_case.slug = nil
    if @this_case.update(case_params)
      flash[:success] = 'Case was updated!'
      CaseMailer.send_followers_email(users: @this_case.followers,
                                      this_case: @this_case).deliver_now
      redirect_to @this_case
    else
      set_instance_vars
      render 'edit'
    end
  rescue StandardError => e
    Rollbar.error(e)
  end

  def destroy
    begin
      @this_case = Case.friendly.find(params[:id])
      @this_case.destroy
      flash[:success] = 'Case was removed!'
      CaseMailer.send_deletion_email(users: @this_case.followers,
                                     this_case: @this_case).deliver_now
    rescue ActiveRecord::RecordNotFound
      flash[:alert] = I18n.t('cases_controller.case_not_found_message')
    end
    redirect_to root_path
  end

  def history
    @this_case = Case.friendly.find(params[:case_slug])
    # reorder: the association already sorts oldest first, which would win over order.
    @case_history = @this_case.versions.reorder(created_at: :desc, id: :desc)
  rescue ActiveRecord::RecordNotFound # rubocop:todo Lint/SuppressedException
  end

  def after_sign_up_path_for(resource)
    stored_location_for(resource) || super
  end

  private

  # Reads the typed date in the order the form showed it.
  def read_typed_date
    typed = params[:case][:date]
    return unless typed.is_a?(String)

    stripped = typed.strip
    if VisitorDates::ISO_DATE.match?(stripped)
      params[:case][:date] = stripped
      return
    end

    if action_name == 'create'
      params[:case][:date] = nil
      keep_refused_date(stripped) if stripped.present?
      return
    end

    params[:case][:date] = if params[:date_order].blank?
                             legacy_update_date(stripped) || date_reader.parse(stripped)
                           else
                             date_reader.parse(stripped)
                           end
    keep_refused_date(stripped) if stripped.present? && !a_date?(params[:case][:date])
  end

  # Text that only looks like a date, such as April 31, would be saved as nothing.
  def a_date?(value)
    Case.type_for_attribute('date').cast(value).present?
  end

  # A refused date goes back into the field as typed, so it can be corrected. The
  # form keeps the order it was typed in, so saving again cannot change its meaning.
  def keep_refused_date(typed)
    @refused_date = typed
    @visitor_dates = date_reader
  end

  # Tells the case which shape to ask for when a typed date was refused.
  def refused_date_hint
    return {} unless @refused_date

    { missing_date_message: "Please enter a real date as #{date_reader.picker_pattern}." }
  end

  # Uses the order the form was shown in, or the visitor's own.
  def date_reader
    helpers.visitor_dates.typed_in(params[:date_order])
  end

  # Forms opened before the release have no date_order and may show a US long date.
  def legacy_update_date(typed)
    return @this_case.date if typed.blank? || @this_case.blank?
    return typed if typed == VisitorDates.legacy_long(@this_case.date)

    existing = @this_case.date
    %w[mdy dmy ymd].each do |order|
      return existing if VisitorDates.new(order).parse(typed) == existing
    end

    nil
  end

  def case_params # rubocop:todo Metrics/MethodLength
    params[:case][:date] ||= []
    read_typed_date
    params.expect(
      case: [:title,
             :age,
             :overview,
             :litigation,
             :community_action,
             :agency_id,
             :cause_of_death,
             :date,
             :state_id,
             :city,
             :address,
             :zipcode,
             :longitude,
             :latitude,
             :avatar,
             :remove_avatar,
             :video_url,
             :summary,
             :blurb,
             { links_attributes: %i[id url title _destroy],
               comments_attributes: %i[comment content commentable_id commentable_type],
               subjects_attributes: %i[name age gender_id ethnicity_id unarmed homeless veteran
                                       mentally_ill id _destroy],
               agency_ids: [] }]
    ).merge(refused_date_hint)
  end

  # from the tutorial (https://gorails.com/episodes/comments-with-polymorphic-associations)
  # why did they set commentable here?
  def set_commentable
    @commentable = Case.friendly.find(params[:id])
  end

  def set_instance_vars
    @agencies = SortCollectionOrdinally.call(collection: Agency.all)
    @states = SortCollectionOrdinally.call(collection: State.all)
    @genders = SortCollectionOrdinally.call(collection: Gender.all, column_name: 'sex')
    @ethnicities = SortCollectionOrdinally.call(collection: Ethnicity.all, column_name: 'title')
  end
end
