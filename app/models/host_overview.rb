class HostOverview
  AgendaItem = Data.define(:time, :property, :bookings, :turnover, :reservation_conflict) do
    def event
      turnover&.event || (:reservation_conflict if reservation_conflict)
    end

    def conflict?
      event.in?(%i[turnover_conflict cleaning_conflict reservation_conflict])
    end
  end

  attr_reader :days

  def initialize(properties:, bookings:, today:, now: ScheduleClock.now)
    @properties = properties
    @bookings = bookings
    @days = today..(today + 6)
    @now = now
  end

  def upcoming_bookings
    week_bookings.select { |booking| booking.status.in?(Booking::CONFIRMED_STATUSES) }
  end

  def pending_bookings
    @bookings.select(&:pending?)
  end

  def completed_bookings
    zone = Time.find_zone!(Rails.configuration.x.schedule_time_zone)
    month = days.begin.all_month
    @bookings.select do |booking|
      booking.completed? && month.cover?(booking.completed_at&.in_time_zone(zone)&.to_date)
    end
  end

  def agenda
    calendar = HostCalendar.new(properties: @properties, bookings: @bookings, date: days.begin, days: days)
    reservation_items = days.flat_map { |day| operational_items(calendar, day) }
    linked_ids = reservation_items.flat_map(&:bookings).to_set(&:id)
    standalone = week_bookings.reject { |booking| linked_ids.include?(booking.id) }.map do |booking|
      AgendaItem.new(booking.starts_at, booking.property, [booking], nil, nil)
    end
    (reservation_items + standalone).sort_by { |item| [item.time, item.property.id] }
  end

  private

  def week_bookings
    @week_bookings ||= @bookings.select do |booking|
      days.cover?(booking.starts_at.to_date) && booking.status.in?(Booking::ACTIVE_STATUSES) &&
        !booking.cleaning_ended?(now: @now)
    end.sort_by(&:starts_at)
  end

  def operational_items(calendar, day)
    overlaps = calendar.conflicts(day).filter_map do |conflict|
      next unless day == [conflict.starts_at.to_date, days.begin].max

      AgendaItem.new(conflict.starts_at, conflict.first.property, [], nil, conflict)
    end
    turnovers = calendar.turnovers(day).map do |turnover|
      departure = turnover.departure
      AgendaItem.new(departure.check_out, departure.property, turnover.related_cleanings, turnover, nil)
    end
    overlaps + turnovers
  end
end
