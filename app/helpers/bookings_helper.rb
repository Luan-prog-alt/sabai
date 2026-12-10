module BookingsHelper
  def booking_status_label(booking)
    return "Cleaning Done" if booking.completed? || booking.cleaning_window_closed?

    booking.status.humanize
  end

  def pending_cleaning_start_request(booking)
    return unless booking.start_availability == :waiting

    booking.latest_cleaning_start_request
  end

  def cleaner_start_notice(booking)
    request = booking.latest_cleaning_start_request
    return "Start request approved" if request&.approved?
    return unless booking.accepted? && !booking.cleaning_ended?
    return "Start request declined" if request&.declined?

    "Waiting for host approval" if booking.start_availability == :waiting
  end

  def cleaning_start_difference(booking, request)
    difference = request.requested_at - ScheduleClock.instant(booking.starts_at)
    hours, minutes = (difference.abs / 60).round.divmod(60)
    interval = [(pluralize(hours, "hour") if hours.positive?), (pluralize(minutes, "minute") if minutes.positive?)]
    direction = difference.negative? ? "early" : "late"
    "#{interval.compact.join(' ').presence || 'Less than a minute'} #{direction}"
  end

  def booking_deadline_attributes(booking)
    now = ScheduleClock.now
    if booking.cleaning_window_closed?(now: now)
      return { data: { controller: "booking-deadline", booking_deadline_delay_value: 10_000,
                       booking_deadline_retry_value: true } }
    end

    deadline = booking_deadlines(booking).select { |time| time > now }.min
    return {} unless deadline

    delay = ((deadline - now) * 1000).ceil
    { data: { controller: "booking-deadline", booking_deadline_delay_value: delay } }
  end

  private

  def booking_deadlines(booking)
    start = booking.starts_at
    cancellation_cutoff = start - 4.hours + 0.001
    return [cancellation_cutoff] if booking.pending?
    return [booking.ends_at] if booking.in_progress?
    return [] unless booking.accepted?

    tolerance = booking.start_tolerance_window
    [cancellation_cutoff, start.beginning_of_day, tolerance.begin,
     tolerance.end + 0.001, start.beginning_of_day + 1.day, booking.ends_at]
  end
end
