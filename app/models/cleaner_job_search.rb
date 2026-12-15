class CleanerJobSearch
  APPLICATION_STATUSES = %w[available pending].freeze
  SORT_OPTIONS = %w[price date].freeze

  attr_reader :filters

  def initialize(cleaner:, applications:, browse_without_availability:, params:)
    @cleaner = cleaner
    @applications = applications
    @browse_without_availability = browse_without_availability
    @filters = {
      max_distance: nonnegative_integer(params[:max_distance]),
      min_price: nonnegative_integer(params[:min_price]),
      cleaning_date: parse_date(params[:cleaning_date]),
      application_status: APPLICATION_STATUSES.find { |status| status == params[:application_status] },
      sort: SORT_OPTIONS.find { |sort| sort == params[:sort] }
    }.compact
  end

  def call(open_jobs)
    matches = open_jobs.select { |job| matches_filters?(job) }
    order(eligible_jobs(matches))
  end

  def filtering?
    filters.except(:sort).any?
  end

  def by_distance?
    filters[:sort].nil?
  end

  private

  def nonnegative_integer(value)
    number = Integer(value, 10, exception: false)
    number if number && number >= 0
  end

  def parse_date(value)
    Date.iso8601(value) if value.is_a?(String)
  rescue Date::Error
    nil
  end

  def matches_filters?(job)
    return false if filters[:min_price] && job.suggested_price < filters[:min_price]
    return false if filters[:cleaning_date] && job.starts_at.to_date != filters[:cleaning_date]
    return false unless matches_application?(job)
    return true unless filters[:max_distance]

    distance = job.property.distance_km_to(@cleaner)
    distance && distance <= filters[:max_distance]
  end

  def matches_application?(job)
    application = @applications[job.id]
    case filters[:application_status]
    when "pending" then application&.pending?
    when "available" then application.nil? || application.withdrawn?
    else true
    end
  end

  def eligible_jobs(jobs)
    if filters[:application_status] == "available"
      return [] unless @cleaner.cleaner_profile_complete?

      return available_jobs(jobs)
    end
    return jobs if @browse_without_availability || filters[:application_status] == "pending"

    applied, unapplied = jobs.partition { |job| @applications.key?(job.id) }
    applied + available_jobs(unapplied)
  end

  # Load the weekly schedule and confirmed conflicts once for the selected job windows.
  def available_jobs(jobs)
    return [] if jobs.empty? || !@cleaner.active?

    weekly = @cleaner.availabilities.index_by(&:wday)
    return [] if weekly.empty?

    first_start = jobs.map(&:starts_at).min
    last_end = jobs.map(&:ends_at).max
    conflicts = User.overlapping_bookings(first_start, last_end, nil)
                    .where(cleaner_id: @cleaner.id).pluck(:starts_at, :ends_at)
    jobs.select { |job| fits?(job, weekly, conflicts) }
  end

  def fits?(job, weekly, conflicts)
    starts_at, ends_at = User.booking_window(job.starts_at, job.ends_at)
    return false unless starts_at

    slot = weekly[starts_at.wday]
    return false unless slot && slot.starts_at.seconds_since_midnight <= starts_at.seconds_since_midnight.to_i &&
                        slot.ends_at.seconds_since_midnight >= ends_at.seconds_since_midnight.to_i

    conflicts.none? { |start, finish| start < ends_at && finish > starts_at }
  end

  def order(jobs)
    case filters[:sort]
    when "price" then jobs.sort_by { |job| [-job.suggested_price, job.starts_at, job.id] }
    when "date" then jobs.sort_by { |job| [job.starts_at, job.id] }
    else JobPost.nearest_first(jobs, @cleaner)
    end
  end
end
