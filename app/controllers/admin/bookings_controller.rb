module Admin
  class BookingsController < BaseController
    def index
      authorize Booking, :index?
      @status = params[:status].presence
      @bookings = policy_scope(Booking).includes(:cleaner, property: :user).order(starts_at: :desc)

      if @status && !Booking.statuses.key?(@status)
        redirect_to admin_bookings_path, alert: "Unknown booking status."
      elsif @status
        @bookings = @bookings.where(status: @status)
      end
    end

    def show
      @booking = policy_scope(Booking).includes(:cleaner, :tasks, property: :user).find(params[:id])
      authorize @booking
    end
  end
end
