class Reservation < ApplicationRecord
  belongs_to :property, inverse_of: :reservations

  validates :check_in_at, :check_out_at, presence: true
  validates :check_out_at, comparison: { greater_than: :check_in_at }, if: :check_in_at?
  validates :source, inclusion: { in: %w[demo] }

  # Both reservations and bookings store wall-clock times in ScheduleClock's convention.
  def confirmed_cleanings
    property.bookings.where(status: Booking::CONFIRMED_STATUSES)
            .where(starts_at: check_out_at...check_out_at.tomorrow.beginning_of_day)
  end

  def turnover_fits_before?(next_check_in_at)
    required_minutes = property.cleaning_duration_minutes + property.cleaning_buffer_minutes
    check_out_at + required_minutes.minutes <= next_check_in_at
  end
end
