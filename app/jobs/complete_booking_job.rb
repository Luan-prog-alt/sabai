class CompleteBookingJob < ApplicationJob
  retry_on ActiveRecord::Deadlocked

  def perform(booking_id)
    Booking.find_by(id: booking_id)&.complete_automatically!
  end
end
