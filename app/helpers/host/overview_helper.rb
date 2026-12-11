module Host
  module OverviewHelper
    def host_agenda_destination(item, today:)
      if item.conflict?
        date = [item.time.to_date, today].max
        host_calendar_path(date: date, property_id: item.property.id, anchor: "calendar-day")
      elsif item.bookings.one?
        host_booking_path(item.bookings.first)
      else
        host_turnover_search_path(item.turnover)
      end
    end
  end
end
