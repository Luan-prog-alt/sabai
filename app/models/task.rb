class Task < ApplicationRecord
  belongs_to :booking

  validates :description, presence: true

  def complete!
    raise Booking::InvalidTransition, "Checklist can only be completed during a cleaning" unless booking.in_progress?

    update!(done: true, completed_at: Time.current)
  end
end
