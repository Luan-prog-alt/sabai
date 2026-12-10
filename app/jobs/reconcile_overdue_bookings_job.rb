class ReconcileOverdueBookingsJob < ApplicationJob
  def perform
    Booking.due_for_completion.find_each do |booking|
      CompleteBookingJob.perform_later(booking.id)
    end
  end
end
