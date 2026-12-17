# frozen_string_literal: true

# Shows every case that has a location on one map.
class MapsController < ApplicationController
  before_action :authenticate_user!, except: %i[index show]

  def index
    @case_pins = Maps::CasePinSource.new.payload
  end

  # /maps/:id has no page of its own; older links to it show the full map.
  def show
    index
    render :index
  end

  def after_sign_up_path_for(resource)
    stored_location_for(resource) || super
  end

  def after_sign_in_path_for(resource)
    stored_location_for(resource) || super
  end
end
