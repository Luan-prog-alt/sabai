# A read-only match against the Job Board and the cleaner's schedule.
class CleanerOpportunityMatches
  Candidate = Data.define(:job_post_id, :starts_at, :ends_at, :required_duration_minutes, :neighborhood,
                          :geographic_area_id, :suggested_price, :gap_starts_at, :gap_ends_at, :pending_request_ids)

  def initialize(cleaner)
    @cleaner = cleaner
  end

  def call(range: nil, max_distance: nil)
    return [] unless @cleaner.cleaner?

    jobs = available_jobs(range, max_distance)
    return [] if jobs.empty?

    gaps = CleanerScheduleGaps.new(@cleaner).call(range: range)
    gaps_by_date = gaps.group_by { |gap| gap.starts_at.to_date }
    request_ids = gaps.flat_map(&:pending_request_ids)
    pending = Pundit.policy_scope!(@cleaner, Booking).pending.where(id: request_ids).index_by(&:id)
    service_areas = @cleaner.service_areas.to_a
    neighborhoods = @cleaner.neighborhoods.to_s.split(",").map { |name| GeographicArea.normalize_component(name) }

    jobs.filter_map do |job|
      next unless serves?(job.property, service_areas, neighborhoods)

      gap = matching_gap(job, gaps_by_date.fetch(job.starts_at.to_date, []))
      candidate(job, gap, pending) if gap
    end
  end

  private

  def available_jobs(range, max_distance)
    scope = Pundit.policy_scope!(@cleaner, JobPost).open.upcoming
    scope = scope.where(starts_at: range) if range
    jobs = scope.includes(:property).select { |job| Pundit.policy!(@cleaner, job).apply? }
    applications = @cleaner.job_applications.where(job_post_id: jobs.map(&:id)).index_by(&:job_post_id)
    CleanerJobSearch.new(cleaner: @cleaner, applications: applications, browse_without_availability: false,
                         params: { application_status: "available", sort: "date", max_distance: max_distance&.to_s })
                    .call(jobs)
  end

  def serves?(property, service_areas, neighborhoods)
    return neighborhoods.include?(GeographicArea.normalize_component(property.neighborhood)) if service_areas.empty?

    location = property.slice(*Property::GEOGRAPHIC_FIELDS).symbolize_keys
    service_areas.any? { |area| area.matches_location?(**location) }
  end

  def matching_gap(job, gaps)
    return if job.ends_at - job.starts_at < job.property.cleaning_duration_minutes.minutes

    gaps.find { |gap| gap.starts_at <= job.starts_at && job.ends_at <= gap.ends_at }
  end

  def candidate(job, gap, pending)
    window = job.starts_at...job.ends_at
    pending_ids = gap.pending_request_ids.select do |id|
      request = pending[id]
      request && window.overlap?(request.starts_at...request.ends_at)
    end
    Candidate.new(job_post_id: job.id, starts_at: job.starts_at, ends_at: job.ends_at,
                  required_duration_minutes: job.property.cleaning_duration_minutes,
                  suggested_price: job.suggested_price,
                  neighborhood: job.property.neighborhood, geographic_area_id: job.property.geographic_area_id,
                  gap_starts_at: gap.starts_at, gap_ends_at: gap.ends_at, pending_request_ids: pending_ids.freeze)
  end
end
