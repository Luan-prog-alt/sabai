module Cleaner
  class BookingsController < ApplicationController
    before_action :require_cleaner
    before_action :set_booking, only: %i[show accept decline start complete complete_task]

    def index
      now = Time.current
      @today = now.to_date
      bookings = policy_scope(Booking).includes(:property).order(:starts_at).to_a
      scheduled = bookings.select { |booking| booking.accepted? || booking.in_progress? }
      @requests = bookings.select(&:pending?)
      load_dashboard_schedule(scheduled, now)
      load_dashboard_history(bookings, now.all_week)
      @scheduled_dates = (scheduled + @completed_jobs).to_set { |booking| booking.starts_at.to_date }
      @availability = current_user.availabilities.index_by(&:wday)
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
      redirect_to cleaner_booking_path(@booking), notice: "Booking accepted.", status: :see_other
    rescue Booking::InvalidTransition, ActiveRecord::RecordInvalid => e
      redirect_to cleaner_booking_path(@booking), alert: transition_error(e), status: :see_other
    end

    def decline
      authorize @booking, :decline?
      @booking.decline!
      redirect_to cleaner_bookings_path(anchor: "requests"), notice: "Booking declined.", status: :see_other
    rescue Booking::InvalidTransition, ActiveRecord::RecordInvalid => e
      redirect_to cleaner_booking_path(@booking), alert: transition_error(e), status: :see_other
    end

    def start
      authorize @booking, :start?
      @booking.start!
      redirect_to cleaner_booking_path(@booking), notice: "Cleaning started.", status: :see_other
    rescue Booking::InvalidTransition, ActiveRecord::RecordInvalid => e
      redirect_to cleaner_booking_path(@booking), alert: transition_error(e), status: :see_other
    end

    def complete
      authorize @booking, :complete?
      @booking.complete!
      redirect_to cleaner_booking_path(@booking), notice: "Cleaning completed.", status: :see_other
    rescue Booking::InvalidTransition, ActiveRecord::RecordInvalid => e
      redirect_to cleaner_booking_path(@booking), alert: transition_error(e), status: :see_other
    end

    def complete_task
      task = @booking.tasks.find(params[:task_id])
      authorize @booking, :complete_task?
      task.complete!
      redirect_to cleaner_booking_path(@booking), notice: "Checklist task completed.", status: :see_other
    rescue ActiveRecord::RecordNotFound
      head :not_found
    rescue ActiveRecord::RecordInvalid => e
      redirect_to cleaner_booking_path(@booking), alert: e.record.errors.full_messages.to_sentence, status: :see_other
    rescue Booking::InvalidTransition => e
      redirect_to cleaner_booking_path(@booking), alert: e.message, status: :see_other
    end

    private

    def load_dashboard_schedule(scheduled, now)
      @today_jobs = scheduled.select { |booking| booking.starts_at.to_date == @today }
      @ongoing_jobs = scheduled.select(&:in_progress?) - @today_jobs
      @upcoming_jobs = scheduled.select { |booking| booking.accepted? && booking.starts_at.to_date > @today }
      @featured_job = featured_dashboard_job(scheduled, now)
      @featured_job&.tasks&.load
    end

    def featured_dashboard_job(scheduled, now)
      scheduled.find(&:in_progress?) ||
        @today_jobs.find { |booking| booking.ends_at > now } ||
        @upcoming_jobs.first
    end

    def load_dashboard_history(bookings, week)
      @completed_jobs = bookings.select(&:completed?).sort_by do |booking|
        booking.completed_at || booking.starts_at
      end.reverse
      @weekly_total = @completed_jobs.sum { |booking| week.cover?(booking.completed_at) ? booking.price : 0 }

      displayed = @requests + @completed_jobs + @today_jobs + @ongoing_jobs + @upcoming_jobs
      @past_jobs = (bookings - displayed).reverse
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
