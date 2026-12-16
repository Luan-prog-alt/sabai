module Host
  module TurnoverSearchPath
    def host_turnover_search_path(turnover, now: ScheduleClock.now, prefill: false)
      window = turnover.suggested_cleaning_window(now: now)
      period = if window && prefill
                 { cleaning_date: window.first.to_date.iso8601, start_time: window.first.strftime("%H:%M"),
                   end_time: window.last.strftime("%H:%M"), prefill: 1 }
               elsif window
                 { starts_at: window.first.strftime("%Y-%m-%dT%H:%M"),
                   ends_at: window.last.strftime("%Y-%m-%dT%H:%M") }
               else
                 { cleaning_date: turnover.departure.check_out.to_date, prefill: 1 }
               end
      new_host_property_booking_path(turnover.departure.property, **period)
    end
  end

  module CalendarsHelper
    include TurnoverSearchPath

    PROPERTY_COLORS = {
      emerald: %w[#C5E5D5 #064E3B],
      royal_blue: %w[#CDDBF7 #001A6E],
      gold: %w[#F3DDB8 #854D0E],
      lavender: %w[#DDD5ED #5B427E],
      teal: %w[#BFE4E6 #155E63],
      terracotta: %w[#E8D5C9 #79452E],
      dusty_pink: %w[#F0D1E0 #90365E],
      olive: %w[#DFE7B9 #4D601C],
      sky_blue: %w[#C8E6FA #075985],
      slate: %w[#D9DFE8 #475569],
      peach: %w[#FAD8C4 #9A3412],
      violet: %w[#E5D0FA #6B21A8]
    }.freeze

    CALENDAR_EVENTS = {
      check_in: ["Check-in", "arrow-right-to-bracket"],
      checkout: ["Checkout", "arrow-right-from-bracket"],
      cleaning: ["Cleaning needed", "broom"],
      turnover: ["Same-day turnover", "right-left"],
      conflict: ["Conflict", "triangle-exclamation"],
      cleaning_scheduled: ["Cleaning scheduled", "broom"],
      turnover_conflict: ["Turnover conflict", "triangle-exclamation"],
      cleaning_conflict: ["Cleaning conflict", "triangle-exclamation"],
      reservation_conflict: ["Reservation conflict", "triangle-exclamation"]
    }.freeze

    CALENDAR_EVENT_BADGES = {
      conflict: %w[Conflict Conflicts Conflict],
      turnover: %w[Turnover Turnovers Turn],
      check_in: %w[Check-in Check-ins In],
      checkout: %w[Checkout Checkouts Out],
      cleaning: %w[Cleaning Cleanings Clean],
      cleaning_scheduled: ["Cleaning scheduled", "Cleanings scheduled", "Set"]
    }.freeze

    def host_calendar_day_events(calendar, date)
      conflicts = calendar.conflicts(date)
      conflicting_stays = conflicts.flat_map { |conflict| [conflict.first, conflict.second] }
      departures = calendar.departures(date) - conflicting_stays
      arrivals = calendar.arrivals(date) - conflicting_stays
      checkout_events = calendar.turnovers(date).select { |item| departures.include?(item.departure) }
      by_event = checkout_events.group_by(&:event)
      conflicts_count = by_event.fetch(:turnover_conflict, []).size + by_event.fetch(:cleaning_conflict, []).size
      turnovers = checkout_events.select(&:same_day?)

      {
        conflict: conflicts.size + conflicts_count,
        turnover: by_event.fetch(:turnover, []).size,
        check_in: (arrivals - turnovers.map(&:next_arrival)).size,
        checkout: (departures - turnovers.map(&:departure)).size,
        cleaning: by_event.fetch(:cleaning, []).size,
        cleaning_scheduled: by_event.fetch(:cleaning_scheduled, []).size
      }.select { |_, count| count.positive? }
    end

    def host_calendar_event_label(event)
      CALENDAR_EVENTS.fetch(event)
      I18n.t("host.calendar.events.#{event}")
    end

    def host_calendar_badge_labels(event, count)
      CALENDAR_EVENT_BADGES.fetch(event)
      full = I18n.t("host.calendar.badges.#{event}", count: count)
      compact_key = count == 1 ? :compact_one : :compact_other
      compact = I18n.t("host.calendar.badges.#{event}.#{compact_key}", count: count)
      [full, compact]
    end

    def calendar_duration(minutes)
      days, remainder = minutes.divmod(24 * 60)
      hours, remaining = remainder.divmod(60)
      parts = [("#{days}d" if days.positive?), ("#{hours}h" if hours.positive?),
               ("#{remaining}min" if remaining.positive?)]
      parts.compact.join(" ").presence || "0min"
    end

    def calendar_stay_period(stay)
      "#{l(stay.check_in, format: :day_month_time)} – #{l(stay.check_out, format: :day_month_time)}"
    end

    def host_cleaning_date_data(turnovers, conflicts)
      return if turnovers.empty? && conflicts.empty?

      events = turnovers.map(&:event)
      events << :reservation_conflict if conflicts.any?
      suggestion = turnovers.reject { |turnover| turnover.confirmed_cleanings.any? }
                            .filter_map(&:suggested_cleaning_window).first
      { label: events.uniq.map { |event| host_calendar_event_label(event) }.join(", "),
        conflict: events.any? { |event| event.to_s.end_with?("_conflict") },
        windows: turnovers.map { |turnover| [turnover.departure.check_out.iso8601, turnover.safe_end&.iso8601] },
        suggestion: suggestion&.map { |time| time.strftime("%H:%M") } }
    end

    def calendar_property_palette(properties)
      palette = PROPERTY_COLORS.keys
      properties.sort_by(&:id).each_with_index.to_h { |property, index| [property.id, palette[index % palette.size]] }
    end

    def calendar_property_style(color)
      fill, ink = PROPERTY_COLORS.fetch(color)
      "--stay-fill: #{fill}; --stay-ink: #{ink}"
    end

    def host_calendar_event_icon(event)
      _, icon = CALENDAR_EVENTS.fetch(event)
      label = host_calendar_event_label(event)
      style = event.to_s.end_with?("_conflict") ? :conflict : event
      tag.i(class: "fa-solid fa-#{icon} host-calendar-event-#{style}", title: label, aria: { hidden: true })
    end
  end
end
