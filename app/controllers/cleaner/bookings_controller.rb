module Cleaner
  class BookingsController < ApplicationController
    before_action :require_cleaner
    before_action :set_booking, only: %i[show accept decline start complete complete_task]

    def index
      @bookings = policy_scope(Booking).includes(:property).order(starts_at: :asc)
    end

    def show
      authorize @booking
    end

    def accept
      authorize @booking, :accept?
      @booking.accept!
      redirect_to cleaner_booking_path(@booking), notice: "Booking accepted."
    rescue Booking::InvalidTransition, ActiveRecord::RecordInvalid => e
      redirect_to cleaner_booking_path(@booking), alert: transition_error(e)
    end

    def decline
      authorize @booking, :decline?
      @booking.decline!
      redirect_to cleaner_bookings_path, notice: "Booking declined."
    rescue Booking::InvalidTransition, ActiveRecord::RecordInvalid => e
      redirect_to cleaner_booking_path(@booking), alert: transition_error(e)
    end

    def start
      authorize @booking, :start?
      @booking.start!
      redirect_to cleaner_booking_path(@booking), notice: "Cleaning started."
    rescue Booking::InvalidTransition, ActiveRecord::RecordInvalid => e
      redirect_to cleaner_booking_path(@booking), alert: transition_error(e)
    end

    def complete
      authorize @booking, :complete?
      @booking.complete!
      redirect_to cleaner_booking_path(@booking), notice: "Cleaning completed."
    rescue Booking::InvalidTransition, ActiveRecord::RecordInvalid => e
      redirect_to cleaner_booking_path(@booking), alert: transition_error(e)
    end

    def complete_task
      task = @booking.tasks.find(params[:task_id])
      authorize @booking, :complete_task?
      task.complete!
      redirect_to cleaner_booking_path(@booking), notice: "Checklist task completed."
    rescue ActiveRecord::RecordNotFound
      head :not_found
    rescue ActiveRecord::RecordInvalid => e
      redirect_to cleaner_booking_path(@booking), alert: e.record.errors.full_messages.to_sentence
    rescue Booking::InvalidTransition => e
      redirect_to cleaner_booking_path(@booking), alert: e.message
    end

    private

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
