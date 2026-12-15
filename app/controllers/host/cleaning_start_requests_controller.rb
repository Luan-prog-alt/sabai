module Host
  class CleaningStartRequestsController < ApplicationController
    before_action -> { require_role!(:host) }
    before_action :set_booking

    def approve
      resolve_request(t("host.bookings.flashes.start_approved")) do
        @booking.approve_start_request!(params[:request_id])
      end
    end

    def decline
      resolve_request(t("host.bookings.flashes.start_declined")) do
        @booking.decline_start_request!(params[:request_id])
      end
    end

    private

    def set_booking
      @booking = policy_scope(Booking).find(params[:id])
      authorize @booking, :decide_start?
    end

    def resolve_request(notice)
      yield
      redirect_to host_booking_path(@booking), notice: notice, status: :see_other
    rescue Booking::InvalidTransition => e
      redirect_to host_booking_path(@booking), alert: e.message, status: :see_other
    rescue ActiveRecord::RecordInvalid => e
      redirect_to host_booking_path(@booking), alert: e.record.errors.full_messages.to_sentence, status: :see_other
    end
  end
end
