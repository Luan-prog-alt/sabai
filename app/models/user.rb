class User < ApplicationRecord
  # Include default devise modules. Others available are:
  # :confirmable, :lockable, :timeoutable, :trackable and :omniauthable
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable

  include AreaLocated

  # O ponto do cleaner é o do primeiro bairro que ele atende. Ele nunca informa endereço.
  self.area_source = :neighborhoods

  enum :role, { host: "host", cleaner: "cleaner", admin: "admin" }, default: "host"
  # Plano de repasse do cleaner: o plus antecipa o pagamento e dá destaque nas candidaturas.
  enum :payout_plan, { standard: "standard", plus: "plus" }, default: "standard", prefix: :payout, validate: true

  has_many :properties, dependent: :destroy, inverse_of: :user
  has_many :host_bookings, through: :properties, source: :bookings
  has_many :cleaner_bookings, class_name: "Booking", foreign_key: :cleaner_id, dependent: :restrict_with_exception
  has_many :availabilities, dependent: :destroy, inverse_of: :user
  has_many :support_tickets, dependent: :destroy
  has_many :job_applications, foreign_key: :cleaner_id, dependent: :destroy, inverse_of: :cleaner
  has_many :notifications, foreign_key: :recipient_id, dependent: :destroy, inverse_of: :recipient

  has_many :cleaner_service_areas, foreign_key: :cleaner_id, dependent: :destroy, inverse_of: :cleaner
  has_many :service_areas, through: :cleaner_service_areas, source: :geographic_area

  # Depois das associações: as avaliações do cleaner passam por cleaner_bookings.
  include CleanerRating

  validates :price_per_cleaning, numericality: { greater_than_or_equal_to: 0 }, if: :cleaner?

  scope :active, -> { where(active: true) }
  scope :cleaners, -> { where(role: :cleaner) }

  # A comma-separated list declares a neighborhood if any item contains a non-space character.
  DECLARED_NEIGHBORHOOD = /[^,[:space:]]/

  scope :with_complete_cleaner_profile, lambda {
    cleaners.where("users.price_per_cleaning > 0 AND users.neighborhoods ~ ?", DECLARED_NEIGHBORHOOD.source)
  }

  def cleaner_profile_complete?
    cleaner? && price_per_cleaning.to_i.positive? && DECLARED_NEIGHBORHOOD.match?(neighborhoods)
  end

  def self.available_for(starts_at, ends_at, exclude_booking_id: nil)
    window = booking_window(starts_at, ends_at)
    return none unless window

    cleaners_available_during(*window, exclude_booking_id: exclude_booking_id)
  end

  def self.booking_window(starts_at, ends_at)
    starts_at = parse_booking_time(starts_at)
    ends_at = parse_booking_time(ends_at)
    return unless starts_at && ends_at && ends_at > starts_at && starts_at.to_date == ends_at.to_date

    [starts_at, ends_at]
  end

  def self.cleaners_available_during(starts_at, ends_at, exclude_booking_id:)
    booked_cleaners = overlapping_bookings(starts_at, ends_at, exclude_booking_id).select(:cleaner_id)
    cleaners_working_during(starts_at, ends_at).active.where.not(id: booked_cleaners).distinct
  end

  def self.cleaners_working_during(starts_at, ends_at)
    cleaners.joins(:availabilities)
            .where(availabilities: { wday: starts_at.wday })
            .where("availabilities.starts_at <= ? AND availabilities.ends_at >= ?",
                   starts_at.strftime("%H:%M:%S"), ends_at.strftime("%H:%M:%S"))
  end

  def self.overlapping_bookings(starts_at, ends_at, exclude_booking_id)
    bookings = Booking.where(status: Booking::CONFIRMED_STATUSES).overlapping(starts_at, ends_at)
    exclude_booking_id ? bookings.where.not(id: exclude_booking_id) : bookings
  end

  def self.parse_booking_time(value)
    return value.in_time_zone if value.respond_to?(:in_time_zone)
    return if value.blank?

    Time.zone.parse(value)
  rescue ArgumentError, TypeError
    nil
  end
end
