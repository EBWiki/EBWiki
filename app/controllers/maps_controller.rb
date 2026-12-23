# frozen_string_literal: true

# Shows every case that has a location on one map.
class MapsController < ApplicationController
  include MapsHelper

  layout 'maps', only: :globe

  before_action :authenticate_user!, except: %i[index show globe cases]

  def index
    @case_pins = Maps::CasePinSource.new.payload
  end

  # /maps/:id has no page of its own; older links to it show the full map.
  def show
    index
    render :index
  end

  def globe
    @cases_url = cases_maps_path(format: :json)
    @flat_map_url = maps_path
    @open_first_case = params[:open_case].present?
  end

  def cases
    render json: public_case_points(exact_coordinates: user_signed_in?)
  end

  def after_sign_up_path_for(resource)
    stored_location_for(resource) || super
  end

  def after_sign_in_path_for(resource)
    stored_location_for(resource) || super
  end
end
