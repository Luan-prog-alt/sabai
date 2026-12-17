module HistoricalDemoCleaning
  # Completed fixtures use a valid future slot at creation, then get their historical
  # dates without accepting a request or releasing any competing bookings.
  def self.backdate!(booking, starts_at, created_at: nil)
    ends_at = starts_at + (booking.ends_at - booking.starts_at)
    completed_at = ScheduleClock.instant(ends_at)
    booking.update!(starts_at: starts_at, ends_at: ends_at,
                    started_at: ScheduleClock.instant(starts_at), completed_at: completed_at)
    task_attributes = { done: true, completed_at: completed_at }
    task_attributes.merge!(created_at: created_at, updated_at: completed_at) if created_at
    # These checklist fixtures should not broadcast live booking changes.
    booking.tasks.update_all(task_attributes)
    booking
  end

  def self.available_placeholder(cleaner, duration:)
    return unless cleaner.cleaner_profile_complete?

    hours = cleaner.availabilities.index_by(&:wday)
    (1..28).each do |days_ahead|
      date = ScheduleClock.today + days_ahead
      next unless (availability = hours[date.wday])

      clock = availability.starts_at
      starts_at = Time.zone.local(date.year, date.month, date.day, clock.hour, clock.min, clock.sec)
      return starts_at if User.available_for(starts_at, starts_at + duration).exists?(cleaner.id)
    end

    nil
  end
end
