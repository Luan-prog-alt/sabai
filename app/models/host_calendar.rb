class HostCalendar
  Stay = Data.define(:reservation, :check_in, :check_out) do
    delegate :property, to: :reservation

    def occupied_on?(date)
      last_occupied_day = check_out.to_date
      last_occupied_day -= 1 if check_out == check_out.beginning_of_day
      date.between?(check_in.to_date, last_occupied_day)
    end
  end
  Conflict = Data.define(:first, :second, :starts_at, :ends_at)
  Turnover = Data.define(:departure, :next_arrival, :related_cleanings) do
    def event
      return :cleaning_conflict if conflicting_cleanings.any?
      return :turnover_conflict if deficit_minutes.positive?
      return :turnover if same_day?

      confirmed_cleanings.empty? ? :cleaning : :cleaning_scheduled
    end

    def confirmed_cleanings
      related_cleanings.reject(&:pending?)
    end

    def conflicting_cleanings
      confirmed_cleanings.select do |booking|
        booking.starts_at < departure.check_out || (safe_end && booking.ends_at > safe_end)
      end
    end

    def available_minutes
      next_arrival && ((next_arrival.check_in - departure.check_out) / 60).floor
    end

    def required_minutes
      property = departure.property
      property.cleaning_duration_minutes + property.cleaning_buffer_minutes
    end

    def deficit_minutes
      available_minutes ? [required_minutes - available_minutes, 0].max : 0
    end

    def safe_end
      return unless next_arrival

      next_arrival.check_in - departure.property.cleaning_buffer_minutes.minutes
    end

    def same_day?
      next_arrival&.check_in&.to_date == departure.check_out.to_date
    end

    def suggested_cleaning_window(now: ScheduleClock.now)
      starts_at = [departure.check_out, now.beginning_of_minute + 1.minute].max
      ends_at = starts_at + departure.property.cleaning_duration_minutes.minutes
      return unless starts_at.to_date == departure.check_out.to_date && starts_at.to_date == ends_at.to_date
      return if starts_at > ScheduleClock.latest || (safe_end && ends_at > safe_end)

      [starts_at, ends_at]
    end
  end

  attr_reader :month, :weeks

  def initialize(properties:, bookings:, date:, days: nil)
    @month = date.all_month
    grid_start = month.begin.beginning_of_week(:monday)
    grid_end = month.end.end_of_week(:monday)
    @weeks = (grid_start..grid_end).each_slice(7).to_a
    from = (days&.begin || grid_start).in_time_zone
    until_time = ((days&.end || grid_end) + 1).in_time_zone
    @stays = load_stays(properties, from, until_time)
    @arrivals = @stays.group_by { |stay| stay.check_in.to_date }
    @departures = @stays.group_by { |stay| stay.check_out.to_date }
    @stays_by_property = @stays.group_by { |stay| stay.property.id }
    @later_arrivals = load_later_arrivals(properties, until_time)
    booking_end = [until_time, *@later_arrivals.values.map(&:check_in)].max
    scheduled = load_bookings(bookings, properties, from, booking_end)
    @bookings = scheduled.group_by { |booking| booking.starts_at.to_date }
    @cleanings_by_property = scheduled.group_by(&:property_id)
    @conflicts = find_conflicts
  end

  def empty?
    @stays.empty?
  end

  def cleanings(date)
    @bookings.fetch(date, [])
  end

  def arrivals(date)
    @arrivals.fetch(date, [])
  end

  def departures(date)
    @departures.fetch(date, []).sort_by(&:check_out)
  end

  def ongoing(date)
    @stays.select { |stay| stay.check_in.to_date < date && stay.check_out.to_date > date }
  end

  def conflicts(date)
    start = date.in_time_zone
    finish = (date + 1).in_time_zone
    @conflicts.select { |conflict| conflict.starts_at < finish && conflict.ends_at > start }
  end

  def turnovers(date)
    departures(date).filter_map do |departure|
      others = @stays_by_property.fetch(departure.property.id)
      occupied = others.any? do |stay|
        stay != departure && stay.check_in < departure.check_out && stay.check_out > departure.check_out
      end
      next if occupied

      arrival = others.find { |stay| stay.check_in >= departure.check_out } || @later_arrivals[departure.property.id]
      Turnover.new(departure, arrival, related_cleanings(departure, arrival, others))
    end
  end

  def departure_dates
    @departures.keys.sort
  end

  def bookings_for_turnover(turnover, bookings)
    departure = turnover.departure
    stays = @stays_by_property.fetch(departure.property.id)
    related_cleanings(departure, turnover.next_arrival, stays, bookings)
  end

  # Each segment spans the occupied day cards. Keep same-day stays on separate
  # visual tracks even when their actual times do not overlap.
  def segments(week)
    track_ends = []
    @stays.filter_map do |stay|
      first = week.index { |date| stay.occupied_on?(date) }
      next unless first

      last = week.rindex { |date| stay.occupied_on?(date) }
      track = track_ends.index { |previous_last| previous_last < first } || track_ends.length
      track_ends[track] = last
      [stay, first + 1, last + 2, track + 1]
    end
  end

  private

  # Reservation and booking timestamps use the same local schedule representation.
  def load_stays(properties, from, until_time)
    Reservation.where(property: properties, check_in_at: ...until_time, check_out_at: from..)
               .includes(:property).order(:check_in_at, :id).map do |reservation|
      Stay.new(reservation, reservation.check_in_at, reservation.check_out_at)
    end
  end

  def load_bookings(bookings, properties, from, until_time)
    bookings.where(property: properties, starts_at: ...until_time, ends_at: from...,
                   status: Booking::ACTIVE_STATUSES + ["completed"])
            .includes(:cleaner, :property).reorder(:starts_at, :id).to_a
  end

  def load_later_arrivals(properties, until_time)
    Reservation.where(property: properties, check_in_at: until_time..)
               .select("DISTINCT ON (property_id) reservations.*").order(:property_id, :check_in_at, :id)
               .to_h do |reservation|
      [reservation.property_id, Stay.new(reservation, reservation.check_in_at, reservation.check_out_at)]
    end
  end

  def related_cleanings(departure, arrival, stays, bookings = @cleanings_by_property.fetch(departure.property.id, []))
    checkout = departure.check_out
    checkin = arrival&.check_in
    day_end = checkout.tomorrow.beginning_of_day
    from = [checkout.beginning_of_day, departure.check_in].max
    until_time = [day_end, checkin].compact.max
    bookings.select do |booking|
      booking.starts_at < until_time && booking.ends_at > from &&
        !another_checkout_owns_cleaning?(booking, departure, stays)
    end
  end

  def another_checkout_owns_cleaning?(booking, departure, stays)
    stays.any? do |stay|
      stay != departure && stay.check_out.to_date == departure.check_out.to_date &&
        booking.starts_at >= stay.check_in &&
        (stay.check_out - booking.starts_at).abs < (departure.check_out - booking.starts_at).abs
    end
  end

  def find_conflicts
    @stays_by_property.values.flat_map do |stays|
      stays.each_with_index.flat_map do |first, index|
        stays.drop(index + 1).take_while { |second| second.check_in < first.check_out }.map do |second|
          Conflict.new(first, second, second.check_in, [first.check_out, second.check_out].min)
        end
      end
    end
  end
end
