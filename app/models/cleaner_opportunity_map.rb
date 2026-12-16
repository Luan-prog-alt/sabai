# Read-only schedule entries for the Cleaner's opportunity map and its ordered list.
class CleanerOpportunityMap
  Entry = Data.define(:kind, :record_id, :starts_at, :ends_at, :neighborhood, :coordinates,
                      :duration_minutes, :suggested_price, :pending_request_ids)

  def initialize(cleaner, now: ScheduleClock.now)
    @cleaner = cleaner
    @now = now
  end

  def call(range: @now..ScheduleClock.latest(now: @now))
    return [] unless @cleaner.cleaner?

    (appointments(range) + opportunities(range)).sort_by { |entry| [entry.starts_at, entry.kind, entry.record_id] }
  end

  private

  def appointments(range)
    from = range.begin || @now
    to = range.end || ScheduleClock.latest(now: @now)
    CleanerScheduleConflicts.new(@cleaner, now: @now).active_bookings_overlapping(from, to)
                            .where(status: Booking::CONFIRMED_STATUSES).includes(:property).map do |booking|
      property = booking.property
      Entry.new(kind: :appointment, record_id: booking.id, starts_at: booking.starts_at, ends_at: booking.ends_at,
                **map_location(property), duration_minutes: property.cleaning_duration_minutes,
                suggested_price: nil, pending_request_ids: [].freeze)
    end
  end

  def opportunities(range)
    matches = CleanerOpportunityMatches.new(@cleaner).call(range: range)
    jobs = Pundit.policy_scope!(@cleaner, JobPost).open.upcoming.where(id: matches.map(&:job_post_id))
                 .includes(:property).index_by(&:id)
    matches.filter_map do |candidate|
      job = jobs[candidate.job_post_id]
      next unless job

      Entry.new(kind: :opportunity, record_id: job.id, starts_at: candidate.starts_at, ends_at: candidate.ends_at,
                **map_location(job.property), duration_minutes: candidate.required_duration_minutes,
                suggested_price: candidate.suggested_price, pending_request_ids: candidate.pending_request_ids)
    end
  end

  def map_location(property)
    @desk ||= AssistantDesk.new(@cleaner)
    neighborhood = property.neighborhood if @desk.show_property_details?(property)
    { neighborhood: neighborhood, coordinates: MapPins.point(property)&.freeze }
  end
end
