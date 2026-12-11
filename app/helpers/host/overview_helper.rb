module Host
  module OverviewHelper
    def host_agenda_destination(item, today:)
      if item.conflict?
        date = [item.time.to_date, today].max
        host_calendar_path(date: date, property_id: item.property.id, anchor: "calendar-day")
      elsif item.bookings.one?
        host_booking_path(item.bookings.first)
      else
        new_host_property_booking_path(item.property, **host_agenda_search_times(item))
      end
    end

    private

    def host_agenda_search_times(item)
      starts_at = item.turnover.departure.check_out
      return {} if starts_at <= ScheduleClock.now

      safe_end = item.turnover.safe_end
      ends_at = starts_at + item.property.cleaning_duration_minutes.minutes
      ends_at = safe_end if safe_end&.to_date == starts_at.to_date
      times = { starts_at: starts_at.strftime("%Y-%m-%dT%H:%M") }
      times[:ends_at] = ends_at.strftime("%Y-%m-%dT%H:%M") if User.booking_window(starts_at, ends_at)
      times
    end
  end
end
