class DemoCalendarDataset
  LABEL = "DEMO-CAL-01".freeze
  DAY = Date.new(2026, 12, 18)
  TRAVEL = 30.minutes
  OCCUPYING_STATUSES = Booking::ACTIVE_STATUSES + ["completed"]

  class Conflict < StandardError; end

  def run(apply: false)
    Reservation.transaction do
      @cleaner = demo_account!("fabio.cleaner@sabai.test", :cleaner)
      @host = demo_account!("ana.host@sabai.test", :host)
      puts "#{LABEL} #{apply ? 'apply' : 'dry run'} | fictional data | Brasília time"
      profile_ready = @cleaner.active? && @cleaner.cleaner_profile_complete?
      raise Conflict, "Fabio's profile is incomplete or inactive." unless profile_ready

      @host.lock! if apply
      @locations = Properties.new(@host, @cleaner)
      @properties = @locations.call
      Property.where(id: @properties.values.filter_map(&:id)).order(:id).lock.load if apply
      @cleaner.lock! if apply

      build_plan
      puts "#{@reservations.records.size} new reservations, #{@bookings.size} new cleanings, #{@jobs.size} new jobs"
      raise Conflict, @blockers.join("\n") if @blockers.any?

      if apply && @replacement.requires_correction?
        raise Conflict, "Apply the explicit #{Replacement::CONFIRMATION} local correction first."
      end

      persist_plan! if apply
    end
  end

  private

  def build_plan
    @bookings = []
    @jobs = []
    @blockers = []
    @reservations = Reservations.new(@properties, &method(:report))
    @reservations.plan
    Scenario::CLEANINGS.each { |key, day, clock, status| plan_booking(key, day, clock, status) }
    @replacement = Replacement.new(@properties.fetch(:annex), @cleaner, planned_stays: @reservations.records)
    @replacement.preview
    Scenario::JOBS.each { |key, start, finish, price, purpose| plan_job(key, start, finish, price, purpose) }
    verify_workload
    durations = @bookings.select(&:completed?).map { |booking| booking.ends_at - booking.starts_at }.uniq
    @placeholders = durations.index_with do |duration|
      HistoricalDemoCleaning.available_placeholder(@cleaner, duration: duration) ||
        report("No future validation slot available for historical cleanings of #{duration.to_i / 60} minutes.", true)
    end
  end

  def verify_workload
    kept = @cleaner.cleaner_bookings.where(starts_at: DAY.in_time_zone.all_month)
                   .where("bookings.note LIKE ?", "#{LABEL} cleaning %")
    cleanings = kept.to_a + @bookings
    completed = cleanings.select(&:completed?)
    upcoming = cleanings.select { |booking| booking.accepted? && booking.starts_at > ScheduleClock.now }
    report("At least four historical cleanings and four upcoming confirmations are needed.", true) if
      completed.size < 4 || upcoming.size < 4
    return if completed.any? { |booking| booking.host == @host } && upcoming.any? { |booking| booking.host == @host }

    report("Ana needs both a completed cleaning and a future confirmation.", true)
  end

  def demo_account!(email, role)
    User.find_by(email: email, role: role) || raise(Conflict, "Missing verified #{role} #{email}.")
  end

  def plan_booking(key, day, clock, status)
    property = @properties.fetch(key)
    start = at(day, clock)
    finish = start + property.cleaning_duration_minutes.minutes
    note = "#{LABEL} cleaning #{key} #{day} #{clock}"
    required = day == DAY.day
    return if existing_window?(property.bookings.where(cleaner: @cleaner), note, start...finish, status, required)

    booking = Booking.new(property: property, cleaner: @cleaner, starts_at: start, ends_at: finish, status: status,
                          note: note)
    reason = booking_conflict(booking)
    return report("#{note}: #{reason}", required) if reason

    puts "Plan #{status} #{start.strftime('%d %H:%M')}–#{finish.strftime('%H:%M')} at #{property.name}"
    @bookings << booking
  end

  def booking_conflict(booking)
    start = booking.starts_at
    finish = booking.ends_at
    property = booking.property
    return "outside working hours or booked" unless working_window?(start, finish, past: booking.completed?)
    return "guest stay or check-in buffer conflict" if @reservations.guest_conflict?(property, start, finish)
    return "overlapping booking or insufficient travel time" if booking_overlap?(booking)
    return "overlaps a pending application" if booking.accepted? && competing_application?(start, finish)

    if booking.completed?
      return "historical slot has not ended yet" if ScheduleClock.instant(finish) >= Time.current
    elsif start <= ScheduleClock.now
      return "scheduled start has already passed"
    end

    nil
  end

  def competing_application?(start, finish)
    JobApplication.pending.where(cleaner: @cleaner).joins(:job_post).merge(JobPost.open)
                  .where("job_posts.starts_at < ? AND job_posts.ends_at > ?", finish, start).exists?
  end

  def working_window?(start, finish, past: false)
    if past
      hours = @cleaner.availabilities.find_by(wday: start.wday)
      return hours && hours.starts_at.seconds_since_midnight <= start.seconds_since_midnight &&
             hours.ends_at.seconds_since_midnight >= finish.seconds_since_midnight && start.to_date == finish.to_date
    end

    User.available_for(start, finish).exists?(@cleaner.id)
  end

  def booking_overlap?(booking)
    start = booking.starts_at
    finish = booking.ends_at
    property = booking.property
    occupied = Booking.where(status: OCCUPYING_STATUSES)
    return true if property.bookings.where(status: OCCUPYING_STATUSES).overlapping(start, finish).exists?

    return true if occupied.pending.where(cleaner: @cleaner).overlapping(start, finish).exists?
    return @bookings.any? { |other| overlaps?(other.starts_at, other.ends_at, start, finish) } if booking.pending?

    confirmed = occupied.where(cleaner: @cleaner).where.not(status: :pending)
    return true if confirmed.overlapping(start - TRAVEL, finish + TRAVEL).exists?

    @bookings.any? do |other|
      buffer = other.pending? ? 0.seconds : TRAVEL
      overlaps?(other.starts_at, other.ends_at, start - buffer, finish + buffer)
    end
  end

  def plan_job(key, start_clock, finish_clock, price, purpose)
    property = @properties.fetch(key)
    start = at(18, start_clock)
    finish = at(18, finish_clock)
    note = "#{LABEL} job #{key}"
    scope = JobPost.where(property: property)
    return if existing_window?(scope, note, start...finish, :open, true)

    if (reason = job_conflict(property, key, start, finish))
      return report("#{note}: #{reason}", true)
    end

    puts "Plan job #{start_clock}–#{finish_clock} at #{property.name} (#{purpose})"
    @jobs << JobPost.new(property: property, starts_at: start, ends_at: finish, suggested_price: price, note: note)
  end

  def job_conflict(property, key, start, finish)
    if start <= ScheduleClock.now || start.seconds_since_midnight < property.check_out_minute * 60
      return "start is past or precedes checkout"
    end
    return "duration or guest window conflict" if finish - start < property.cleaning_duration_minutes.minutes ||
                                                  @reservations.guest_conflict?(property, start, finish)
    return "another job or cleaning already occupies the property window" if property_busy?(property, start, finish)

    served = @locations.serves?(property)
    return "unexpected service-area match" unless served == (key != :outside)

    if key == :busy
      return "no confirmed cleaning to demonstrate the conflict" unless confirmed_overlap?(start, finish)
    elsif !working_window?(start, finish) || confirmed_overlap?(start - TRAVEL, finish + TRAVEL)
      return "time window or travel buffer is no longer free"
    end

    nil
  end

  def confirmed_overlap?(start, finish)
    @cleaner.cleaner_bookings.where(status: Booking::CONFIRMED_STATUSES).overlapping(start, finish).exists? ||
      @bookings.any? { |other| other.accepted? && overlaps?(other.starts_at, other.ends_at, start, finish) }
  end

  def property_busy?(property, start, finish)
    JobPost.where(property: property, status: %i[open filled awaiting_payment])
           .where("starts_at < ? AND ends_at > ?", finish, start).exists? ||
      property.bookings.where(status: OCCUPYING_STATUSES).overlapping(start, finish).exists? ||
      @bookings.any? { |other| other.property == property && overlaps?(other.starts_at, other.ends_at, start, finish) }
  end

  def existing_window?(scope, note, window, status, required)
    record = scope.find_by(note: note)
    return false unless record

    if record.starts_at == window.begin && record.ends_at == window.end && record.status == status.to_s
      puts "Preserve #{note} ##{record.id}"
    else
      report("#{note} ##{record.id} changed after creation; preserved.", required)
    end
    true
  end

  def report(message, blocking)
    puts "Conflict: #{message}"
    @blockers << message if blocking
  end

  def overlaps?(first_start, first_finish, start, finish)
    first_start < finish && first_finish > start
  end

  def at(day, clock)
    hour, minute = clock.split(":").map(&:to_i)
    Time.zone.local(2026, 12, day, hour, minute)
  end

  def persist_plan!
    @properties.values.select { |property| property.new_record? || property.will_save_change_to_name? }.each(&:save!)
    @reservations.records.each(&:save!)
    # Seed new accepted fixtures directly so no existing requests or applications are released.
    @bookings.each do |booking|
      booking.completed? ? persist_history!(booking) : booking.save!
    end
    @jobs.each(&:save!)
    @replacement.apply!
  end

  def persist_history!(booking)
    start = booking.starts_at
    finish = booking.ends_at
    placeholder = @placeholders.fetch(finish - start)

    created_at = ScheduleClock.instant(start - 2.days)
    booking.assign_attributes(starts_at: placeholder, ends_at: placeholder + (finish - start),
                              created_at: created_at, completion_method: :manual)
    booking.save!
    HistoricalDemoCleaning.backdate!(booking, start, created_at: created_at)
  end
end
