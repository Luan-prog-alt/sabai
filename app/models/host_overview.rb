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

  def today_bookings
    @today_bookings ||= scheduled_bookings.select do |booking|
      booking.starts_at.to_date == days.begin || booking.in_progress?
    end
  end

  def upcoming_bookings
    @upcoming_bookings ||= scheduled_bookings.select do |booking|
      booking.starts_at.to_date > days.begin && !booking.in_progress?
    end
  end

  def pending_bookings
    @pending_bookings ||= @bookings.select { |booking| booking.pending? && !booking.cleaning_ended?(now: @now) }
                                   .sort_by(&:starts_at)
  end

  def completed_bookings
    zone = Time.find_zone!(Rails.configuration.x.schedule_time_zone)
    month = days.begin.all_month
    @bookings.select do |booking|
      booking.completed? && month.cover?(booking.completed_at&.in_time_zone(zone)&.to_date)
    end
  end

  def attention_items
    @attention_items ||= begin
      items = agenda_attention_items + start_request_attention_items
      items.sort_by { |item| [item.time, item.property.id] }
    end
  end

  def agenda
    @agenda ||= begin
      calendar = HostCalendar.new(properties: @properties, bookings: @bookings, date: days.begin, days: days)
      reservation_items = days.flat_map { |day| operational_items(calendar, day) }
      linked_ids = reservation_items.flat_map(&:bookings).to_set(&:id)
      standalone = week_bookings.reject { |booking| linked_ids.include?(booking.id) }.map do |booking|
        AgendaItem.new(booking.starts_at, booking.property, [booking], nil, nil)
      end
      (reservation_items + standalone).sort_by { |item| [item.time, item.property.id] }
    end
  end

  private

  def scheduled_bookings
    @scheduled_bookings ||= @bookings.select { |booking| booking.cleaning_scheduled?(now: @now) }
                                     .sort_by(&:starts_at)
  end

  def agenda_attention_items
    agenda.select do |item|
      item.conflict? || item.turnover&.confirmed_cleanings&.empty?
    end
  end

  def start_request_attention_items
    @bookings.select { |booking| booking.start_availability(now: @now) == :waiting }
             .map { |booking| AgendaItem.new(booking.starts_at, booking.property, [booking], nil, nil) }
  end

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
