# Read-only conflict detection for a single Cleaner's active bookings.
class CleanerScheduleConflicts
  Conflict = Data.define(:kind, :bookings) do
    def pending?
      bookings.any?(&:pending?)
    end
  end

  def initialize(cleaner, now: ScheduleClock.now)
    @cleaner = cleaner
    @now = now
  end

  def call(range: nil, booking_ids: nil, property_id: nil)
    return [] unless @cleaner.cleaner?

    active = active_bookings.includes(:property)
    selected = range ? active.where(starts_at: range) : active
    selected = selected.where(id: booking_ids) if booking_ids
    selected = selected.where(property_id: property_id) if property_id
    selected.order(:starts_at, :id).flat_map do |booking|
      conflicts = overlaps(active, booking)
      conflicts << Conflict.new(:availability, [booking]) unless within_working_hours?(booking)
      conflicts
    end.uniq
  end

  def active_bookings_overlapping(starts_at, ends_at)
    return Booking.none unless @cleaner.cleaner?

    active_bookings.overlapping(starts_at, ends_at).order(:starts_at, :id)
  end

  private

  def active_bookings
    scoped = Pundit.policy_scope!(@cleaner, Booking)
    confirmed = scoped.where(status: Booking::CONFIRMED_STATUSES).where("ends_at > ?", @now)
    confirmed.or(scoped.pending.where("starts_at > ?", @now))
  end

  def overlaps(active, booking)
    active.overlapping(booking.starts_at, booking.ends_at).where.not(id: booking.id)
          .order(:starts_at, :id).map do |other|
      Conflict.new(:overlap, [booking, other].sort_by { |record| [record.starts_at, record.id] })
    end
  end

  def within_working_hours?(booking)
    window = User.booking_window(booking.starts_at, booking.ends_at)
    window && User.cleaners_working_during(*window).exists?(id: @cleaner.id)
  end
end
