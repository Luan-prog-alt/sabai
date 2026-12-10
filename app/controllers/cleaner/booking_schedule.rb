module Cleaner
  module BookingSchedule
    private

    def require_cleaner
      require_role!(:cleaner)
    end

    def scheduled_bookings
      policy_scope(Booking).where(status: %i[accepted in_progress completed])
    end

    def bookings_during(days)
      scheduled_bookings
        .where(starts_at: days.begin.beginning_of_day...(days.end + 1).beginning_of_day)
        .includes(property: { photo_attachments: :blob })
        .order(:starts_at, :id)
    end
  end
end
