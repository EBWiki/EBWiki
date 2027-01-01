# frozen_string_literal: true

# Case model
class Case < ApplicationRecord
  include CaseSearchable
  include CasePhotoLink
  include PortraitCredit

  MAX_BLURB_CHARACTERS = 500

  enum :cause_of_death, {
    beating: 'beating',
    bombing: 'bombing',
    chemical_agents_or_weapons: 'chemical_agents_or_weapons',
    choking: 'choking',
    drowning: 'drowning',
    medical_neglect: 'medical neglect',
    response_to_medical_emergency: 'response to medical emergency',
    shooting: 'shooting',
    stabbing: 'stabbing',
    suicide: 'suicide',
    taser: 'taser',
    vehicular: 'vehicular'
  }

  belongs_to :state, optional: true
  has_many :links, as: :linkable, dependent: :destroy
  accepts_nested_attributes_for :links, reject_if: :all_blank, allow_destroy: true
  has_many :comments, as: :commentable, dependent: :destroy
  has_many :follows, as: :followable, dependent: :destroy
  has_many :subjects, dependent: :destroy
  accepts_nested_attributes_for :subjects, reject_if: :all_blank, allow_destroy: true

  has_many :case_agencies, dependent: :destroy
  has_many :agencies, through: :case_agencies
  accepts_nested_attributes_for :case_agencies, reject_if: :all_blank, allow_destroy: true
  include CaseHistory

  # Acts as Follows, for follower functionality
  acts_as_followable
  include ExpiresCaseMapPins

  # The date shape to ask for, set only when a typed date was refused.
  attr_accessor :expected_date_format

  # Friendly ID
  extend FriendlyId

  friendly_id :slug_candidates, use: %i[slugged finders]

  # Model Validations
  sanitize :title, :city, :address, :zipcode, :overview, :community_action, :country, :litigation,
           :summary, :blurb

  validate :case_date_validator
  validates :city, presence: { message: 'Please add a city.' }
  validates :state_id, presence: {
    message: 'Please specify the state where this incident occurred before saving.'
  }
  validates :title, presence: { message: 'Please specify a title' }
  validates_associated :subjects
  # validates :subjects, presence: {
  #   message: 'at least one subject is required'
  # }
  validates :summary, presence: {
    message: 'Please use the last field at the bottom of this form ' \
             'to summarize your edits to the case.'
  }

  validates :overview, presence: { message: 'An overview of the case is required' }

  validates :blurb, length: { maximum: MAX_BLURB_CHARACTERS }
  validates :blurb, presence: { message: 'A blurb about the case is required.' }

  before_validation :strip_html_from_blurb

  # Avatar uploader using carrierwave
  mount_uploader :avatar, AvatarUploader

  # Geocoding
  geocoded_by :full_address
  before_save :geocode, if: proc { |art|
    art.address_changed? || art.city_changed? || art.state_id_changed? || art.zipcode_changed?
  } # auto-fetch coordinates

  before_save :set_default_avatar_url, if: :will_save_change_to_avatar?

  # Scopes
  scope :most_recent_occurrences, lambda { |duration|
    where(date: duration.beginning_of_day..Time.current)
  }
  scope :sorted_by_update, lambda { |limit|
    order(updated_at: :desc).limit(limit)
  }
  scope :sorted_by_followers, lambda { |limit|
    order(follows_count: :desc).first(limit)
  }
  scope :with_location, lambda {
    where('latitude is not null AND longitude is not null')
  }

  def full_address
    "#{address} #{city} #{state.ansi_code} #{zipcode}".strip
  end

  def set_default_avatar_url
    self.default_avatar_url = avatar.url
    self.portrait_attribution = FriendlyPhotos::Attribution.new
  end

  def self.find_by_search(query)
    search(query)
  end

  def nearby_cases
    try(:nearbys, 50).try(:order, 'distance') || []
  end

  def case_date_validator
    errors.add(:date, missing_date_message) && return if date.blank?

    errors.add(:date, 'must be in the past') if date > Date.current
  end

  # A date that was typed but not accepted needs the shape to use, not only a
  # request for a date.
  def missing_date_message
    return 'Please enter the date of death.' if expected_date_format.blank?

    "Please enter a real date as #{expected_date_format}."
  end

  def strip_html_from_blurb
    return if blurb.blank?

    self.blurb = ActionController::Base.helpers.strip_tags(blurb)
  end

  # Try building a slug based on the following fields in
  # increasing order of specificity.
  def slug_candidates
    [
      :title,
      %i[title city],
      %i[title city zipcode]
    ]
  end
end

# == Schema Information
#
# Table name: cases
#
#  id                 :integer          not null, primary key
#  address            :string
#  age                :integer
#  avatar             :string
#  blurb              :text
#  cause_of_death     :enum
#  city               :string           not null
#  community_action   :text
#  country            :string
#  date               :date
#  default_avatar_url :string
#  follows_count      :integer          default(0), not null
#  latitude           :float
#  litigation         :text
#  longitude          :float
#  overview           :text             not null
#  portrait_creator     :string
#  portrait_license     :string
#  portrait_license_url :string
#  portrait_source_url  :string
#  remove_avatar      :boolean
#  slug               :string
#  state              :string
#  summary            :text             not null
#  title              :string           not null
#  video_url          :string
#  zipcode            :string
#  created_at         :datetime         not null
#  updated_at         :datetime         not null
#  state_id           :integer
#
# Indexes
#
#  index_cases_on_slug   (slug) UNIQUE
#  index_cases_on_title  (title)
#
