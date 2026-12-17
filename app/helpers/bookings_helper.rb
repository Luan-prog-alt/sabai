module BookingsHelper
  def booking_status_label(booking)
    return I18n.t("bookings.statuses.completed") if booking.completed? || booking.cleaning_window_closed?

    I18n.t("bookings.statuses.#{booking.status}", default: booking.status.humanize)
  end

  def pending_cleaning_start_request(booking)
    return unless booking.start_availability == :waiting

    booking.latest_cleaning_start_request
  end

  def cleaner_start_notice(booking)
    request = booking.latest_cleaning_start_request
    return I18n.t("bookings.start_notice.approved") if request&.approved?
    return unless booking.accepted? && !booking.cleaning_ended?
    return I18n.t("bookings.start_notice.declined") if request&.declined?

    I18n.t("bookings.start_notice.waiting") if booking.start_availability == :waiting
  end

  def cleaning_start_difference(booking, request)
    difference = request.requested_at - ScheduleClock.instant(booking.starts_at)
    hours, minutes = (difference.abs / 60).round.divmod(60)
    parts = [
      (I18n.t("bookings.start_difference.hour", count: hours) if hours.positive?),
      (I18n.t("bookings.start_difference.minute", count: minutes) if minutes.positive?)
    ]
    interval = parts.compact.join(" ").presence || I18n.t("bookings.start_difference.less_than_a_minute")
    I18n.t(difference.negative? ? "bookings.start_difference.early" : "bookings.start_difference.late",
           interval: interval)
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
    cancellation_cutoff = booking.cancellation_deadline(actor: current_user) + 0.001
    return [cancellation_cutoff] if booking.pending?
    return [booking.ends_at] if booking.in_progress?
    return [] unless booking.accepted?

    tolerance = booking.start_tolerance_window
    [cancellation_cutoff, start.beginning_of_day, tolerance.begin,
     tolerance.end + 0.001, start.beginning_of_day + 1.day, booking.ends_at]
  end
end
