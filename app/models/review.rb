class Review < ApplicationRecord
  belongs_to :booking

  validates :rating, inclusion: { in: 1..5 }
  validates :booking_id, uniqueness: true
  validate :booking_is_completed

  private

  def booking_is_completed
    return if booking.blank? || booking.completed?

    errors.add(:booking, "must be completed before it can be reviewed")
  end
end
