module AssistantCleanerSchedule
  private

  def schedule_conflicts(route)
    period = cleaning_timeframe_label(route.timeframe)
    title = copy(:schedule_conflicts_title, period: period)
    # The upcoming schedule includes cleanings already underway, as the Cleaner schedule does.
    range = range_for(route.timeframe) unless route.timeframe == "upcoming"
    conflicts = CleanerScheduleConflicts.new(user, now: now).call(
      range: range, booking_ids: selection["booking_ids"], property_id: selection["property_id"]
    )
    return build(title, [copy(:schedule_conflicts_empty, period: period)]) if conflicts.empty?

    shown = conflicts.first(AssistantDesk::LIMIT)
    lines = shown.map { |conflict| schedule_conflict_line(conflict) }
    lines << copy(:schedule_conflicts_more, count: conflicts.size - shown.size) if shown.size < conflicts.size
    links = shown.flat_map(&:bookings).uniq.map do |booking|
      [copy(:schedule_conflicts_booking, appointment: schedule_appointment(booking)), cleaner_booking_path(booking)]
    end
    first_date = shown.first.bookings.first.starts_at.to_date
    links << [copy(:schedule_conflicts_calendar), cleaner_schedule_path(date: first_date)]
    build(title, lines, links: links)
  end

  def schedule_conflict_line(conflict)
    status = conflict.pending? ? "pending" : "confirmed"
    appointments = conflict.bookings.map { |booking| schedule_appointment(booking) }.to_sentence(locale: locale)
    copy(:"schedule_conflicts_#{status}_#{conflict.kind}", appointments: appointments)
  end

  def schedule_appointment(booking)
    date_format = locale == :'pt-BR' ? "%d/%m/%Y" : "%b %-d, %Y"
    copy(:schedule_conflicts_appointment,
         property: property_label(booking.property),
         date: I18n.l(booking.starts_at.to_date, format: date_format, locale: locale),
         start: booking.starts_at.strftime("%H:%M"), finish: booking.ends_at.strftime("%H:%M"),
         status: copy(booking.pending? ? :schedule_conflicts_pending : :schedule_conflicts_confirmed))
  end
end
