module Cleaner
  class BookingsController < ApplicationController
    REQUEST_FILTERS = %w[pending accepted declined all].freeze
    RECENT_JOBS_LIMIT = 3

    before_action :require_cleaner
    before_action :set_booking, only: %i[show accept decline start cancel complete complete_task]

    def index
      scheduled_now = ScheduleClock.now
      @today = scheduled_now.to_date
      bookings = policy_scope(Booking).includes(:property, :latest_cleaning_start_request).order(:starts_at).to_a
      pending_request_ids = direct_requests.pending.ids.to_set
      @pending_count = pending_request_ids.size
      scheduled = bookings.select { |booking| booking.cleaning_scheduled?(now: scheduled_now) }
      load_dashboard_schedule(scheduled, scheduled_now)
      load_weekly_agenda(bookings, scheduled, pending_request_ids)
      load_dashboard_history(bookings - scheduled, Time.current.all_week)
      load_dashboard_calendar(bookings)
      @availability = current_user.availabilities.index_by(&:wday)
    end

    def requests
      authorize Booking, :index?
      @filters = REQUEST_FILTERS
      @filter = params[:status].presence_in(@filters) || "pending"
      bookings = direct_requests
      @pending_count = bookings.pending.count
      bookings = bookings.where(status: @filter) unless @filter == "all"
      @requests = bookings.includes(property: :user).order(:starts_at, :id)
    end

    def show
      authorize @booking
      return unless request.format.json?

      no_store
      render json: MapboxGeocoder.map_for(@booking.property, exact: policy(@booking).precise_location?) || {}
    end

    def accept
      authorize @booking, :accept?
      @booking.accept!
      redirect_to cleaner_booking_path(@booking), notice: t("cleaner.bookings.flashes.accepted"), status: :see_other
    rescue Booking::InvalidTransition, ActiveRecord::RecordInvalid => e
      redirect_to cleaner_booking_path(@booking), alert: transition_error(e), status: :see_other
    end

    def decline
      authorize @booking, :decline?
      @booking.decline!
      redirect_to cleaner_requests_path, notice: t("cleaner.bookings.flashes.declined"), status: :see_other
    rescue Booking::InvalidTransition, ActiveRecord::RecordInvalid => e
      redirect_to cleaner_booking_path(@booking), alert: transition_error(e), status: :see_other
    end

    def start
      authorize @booking, :start?
      @booking.start!
      message = t("cleaner.bookings.flashes.started") if @booking.in_progress?
      redirect_to cleaner_booking_path(@booking), notice: message, status: :see_other
    rescue Booking::InvalidTransition, ActiveRecord::RecordInvalid => e
      redirect_to cleaner_booking_path(@booking), alert: transition_error(e), status: :see_other
    end

    def cancel
      authorize @booking, :cancel?
      @booking.cancel!(actor: current_user)
      redirect_to cleaner_booking_path(@booking), notice: t("cleaner.bookings.flashes.cancelled"), status: :see_other
    rescue Booking::InvalidTransition, ActiveRecord::RecordInvalid => e
      redirect_to cleaner_booking_path(@booking), alert: transition_error(e), status: :see_other
    end

    def complete
      authorize @booking, :complete?
      @booking.complete!
      redirect_to cleaner_booking_path(@booking), notice: t("cleaner.bookings.flashes.completed"), status: :see_other
    rescue Booking::InvalidTransition, ActiveRecord::RecordInvalid => e
      redirect_to cleaner_booking_path(@booking), alert: transition_error(e), status: :see_other
    end

    def complete_task
      task = @booking.tasks.find(params[:task_id])
      authorize @booking, :complete_task?
      task.complete!
      respond_to do |format|
        format.turbo_stream
        format.html do
          redirect_to cleaner_booking_path(@booking), notice: t("cleaner.bookings.flashes.task_completed"),
                                                      status: :see_other
        end
      end
    rescue ActiveRecord::RecordNotFound
      head :not_found
    rescue ActiveRecord::RecordInvalid => e
      redirect_to cleaner_booking_path(@booking), alert: e.record.errors.full_messages.to_sentence, status: :see_other
    rescue Booking::InvalidTransition => e
      redirect_to cleaner_booking_path(@booking), alert: e.message, status: :see_other
    end

    private

    def direct_requests
      job_board_bookings = JobPost.where.not(booking_id: nil).select(:booking_id)
      policy_scope(Booking).where.not(id: job_board_bookings)
    end

    def load_dashboard_calendar(bookings)
      @calendar_month = (requested_calendar_date || @today).all_month
      calendar_bookings = bookings.select do |booking|
        @calendar_month.cover?(booking.starts_at.to_date) &&
          (booking.completed? || Booking::CONFIRMED_STATUSES.include?(booking.status))
      end
      @calendar_bookings = calendar_bookings.group_by { |booking| booking.starts_at.to_date }
    end

    def requested_calendar_date
      value = params[:calendar_date]
      return unless value.is_a?(String) && value.match?(/\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z/)

      Date.iso8601(value)
    rescue Date::Error
      nil
    end

    def load_dashboard_schedule(scheduled, now)
      @today_jobs = scheduled.select { |booking| booking.starts_at.to_date == @today }
      @ongoing_jobs = scheduled.select(&:in_progress?) - @today_jobs
      @upcoming_jobs = scheduled.select { |booking| booking.accepted? && booking.starts_at.to_date > @today }
      @featured_job = featured_dashboard_job(scheduled, now)
      @featured_job&.tasks&.load
    end

    def load_weekly_agenda(bookings, scheduled, pending_request_ids)
      @agenda_week = @today.all_week
      weekly_cleanings = scheduled.select { |booking| booking.starts_at.to_date <= @agenda_week.end }
      weekly_requests = bookings.select do |booking|
        booking.pending? && pending_request_ids.include?(booking.id) && @agenda_week.cover?(booking.starts_at.to_date)
      end
      @weekly_jobs = (weekly_cleanings + weekly_requests).sort_by(&:starts_at)
    end

    def featured_dashboard_job(scheduled, now)
      scheduled.find(&:in_progress?) ||
        @today_jobs.find { |booking| booking.ends_at > now } ||
        @upcoming_jobs.first
    end

    def load_dashboard_history(bookings, week)
      @earnings_week = week
      history = bookings.reject(&:pending?)
      @past_jobs = history.last(RECENT_JOBS_LIMIT).reverse
      @weekly_total = history.select(&:completed?).sum do |booking|
        week.cover?(booking.completed_at) ? booking.price : 0
      end
    end

    def require_cleaner
      require_role!(:cleaner)
    end

    def set_booking
      @booking = policy_scope(Booking).includes(:property, :tasks).find(params[:id])
    end

    def transition_error(error)
      return error.record.errors.full_messages.to_sentence if error.is_a?(ActiveRecord::RecordInvalid)

      error.message
    end
  end
end
