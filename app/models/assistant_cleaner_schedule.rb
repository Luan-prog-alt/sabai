module AssistantCleanerSchedule
  def cleaner_schedule_gaps(timeframe: "upcoming", date: nil)
    range = cleaner_schedule_range(timeframe, date)
    CleanerScheduleGaps.new(user, now: now).call(range: range)
  end

  private

  def cleaner_schedule_range(timeframe, date)
    date ? date.in_time_zone.all_day : range_for(timeframe)
  end

  def opportunity_map_entries(route)
    range = cleaner_schedule_range(route.timeframe, route.date) || (now..)
    CleanerOpportunityMap.new(user, now: now).call(range: range)
  end

  def schedule_opportunities(route)
    entries = opportunity_map_entries(route)
    empty_message = copy(:schedule_opportunities_empty) unless entries.any? { |entry| entry.kind == :opportunity }
    links = [[copy(:open_jobs), cleaner_jobs_path]]
    build(copy(:schedule_opportunities_title), [empty_message], links: links, map_entries: entries)
  end

  def schedule_day(route)
    range = cleaner_schedule_range(route.timeframe, route.date)
    date = range.begin.to_date
    bookings = scope(Booking).where(status: Booking::CONFIRMED_STATUSES, starts_at: range).includes(:property).to_a
    gaps = cleaner_schedule_gaps(date: date)
    minutes = bookings.sum { |booking| booking.ends_at - booking.starts_at }.div(60)
    heading = copy(:schedule_day_title, date: I18n.l(date, format: :day_month_year, locale: locale))
    summary = copy(:schedule_day_total, count: bookings.size, duration: calendar_duration(minutes),
                                        amount: I18n.with_locale(locale) { money(bookings.sum(&:price)) })
    lines = (bookings + gaps).sort_by(&:starts_at).map { |entry| schedule_day_line(entry) }
    jobs = opportunity_map_entries(route).select { |entry| entry.kind == :opportunity }
    build(heading, [summary, *lines], links: [[copy(:schedule_conflicts_calendar), cleaner_schedule_path(date: date)]],
                                      map_entries: jobs)
  end

  def schedule_day_line(entry)
    times = { start: entry.starts_at.strftime("%H:%M"), finish: entry.ends_at.strftime("%H:%M") }
    unless entry.is_a?(Booking)
      key = entry.pending_request_ids.empty? ? :schedule_day_available : :schedule_day_pending
      return copy(key, **times)
    end

    property = entry.property
    label = property_label(property)
    label = [label, property.neighborhood].compact_blank.join(", ") if show_property_details?(property)
    copy(:schedule_day_booking, **times, property: label)
  end

  def schedule_gaps(route)
    gaps = cleaner_schedule_gaps(timeframe: route.timeframe, date: route.date)
    title = copy(:schedule_gaps_title)
    entries = opportunity_map_entries(route)
    return build(title, [copy(:schedule_gaps_empty)], map_entries: entries) if gaps.empty?

    shown = gaps.first(AssistantDesk::LIMIT)
    lines = shown.map { |gap| schedule_gap_line(gap) }
    lines << copy(:schedule_gaps_more, count: gaps.size - shown.size) if gaps.size > shown.size
    calendar = cleaner_schedule_path(date: gaps.first.starts_at.to_date)
    build(title, lines, links: [[copy(:schedule_conflicts_calendar), calendar]], map_entries: entries)
  end

  def schedule_gap_line(gap)
    date_format = locale == :'pt-BR' ? "%d/%m/%Y" : "%b %-d, %Y"
    key = gap.pending_request_ids.empty? ? :schedule_gaps_interval : :schedule_gaps_pending
    copy(key, date: I18n.l(gap.starts_at.to_date, format: date_format, locale: locale),
              start: gap.starts_at.strftime("%H:%M"), finish: gap.ends_at.strftime("%H:%M"))
  end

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

  def schedule_conflict_line(conflict, &)
    status = conflict.pending? ? "pending" : "confirmed"
    appointments = conflict.bookings.map { |booking| schedule_appointment(booking, &) }.to_sentence(locale: locale)
    copy(:"schedule_conflicts_#{status}_#{conflict.kind}", appointments: appointments)
  end

  def schedule_appointment(booking)
    date_format = locale == :'pt-BR' ? "%d/%m/%Y" : "%b %-d, %Y"
    copy(:schedule_conflicts_appointment,
         property: block_given? ? yield(booking) : property_label(booking.property),
         date: I18n.l(booking.starts_at.to_date, format: date_format, locale: locale),
         start: booking.starts_at.strftime("%H:%M"), finish: booking.ends_at.strftime("%H:%M"),
         status: copy(booking.pending? ? :schedule_conflicts_pending : :schedule_conflicts_confirmed))
  end
end
