class CleanerScheduleGaps
  Interval = Data.define(:starts_at, :ends_at, :pending_request_ids)

  def initialize(cleaner, now: ScheduleClock.now)
    @cleaner = cleaner
    @now = now
  end

  def call(range: nil)
    return [] unless @cleaner.cleaner?

    starts_at = [@now, range&.begin].compact.max
    ends_at = [ScheduleClock.latest(now: @now), range&.end].compact.min
    return [] if starts_at >= ends_at

    hours_by_weekday = @cleaner.availabilities.index_by(&:wday)
    return [] if hours_by_weekday.empty?

    pending, confirmed = CleanerScheduleConflicts.new(@cleaner, now: @now)
                                                 .active_bookings_overlapping(starts_at, ends_at).partition(&:pending?)
    (starts_at.to_date..ends_at.to_date).flat_map do |date|
      hours = hours_by_weekday[date.wday]
      next [] unless hours

      from = [working_time(date, hours.starts_at), starts_at].max
      to = [working_time(date, hours.ends_at), ends_at].min
      gaps_between(from, to, confirmed).map do |gap_start, gap_end|
        requests = pending.select { |booking| booking.starts_at < gap_end && booking.ends_at > gap_start }
        Interval.new(starts_at: gap_start, ends_at: gap_end, pending_request_ids: requests.map(&:id).freeze)
      end
    end
  end

  private

  def working_time(date, time)
    date.in_time_zone.change(hour: time.hour, min: time.min, sec: time.sec, nsec: time.nsec)
  end

  def gaps_between(starts_at, ends_at, confirmed)
    gaps = []
    cursor = starts_at
    confirmed.each do |booking|
      break if cursor >= ends_at || booking.starts_at >= ends_at
      next if booking.ends_at <= cursor

      gaps << [cursor, booking.starts_at] if cursor < booking.starts_at
      cursor = booking.ends_at
    end
    gaps << [cursor, ends_at] if cursor < ends_at
    gaps
  end
end
