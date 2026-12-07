module Admin
  class BookingsController < BaseController
    def index
      authorize Booking, :index?
      if params[:status].present? && !Booking.statuses.key?(params[:status])
        redirect_to admin_bookings_path, alert: "Unknown booking status."
        return
      end

      @status = params[:status]
      @bookings = policy_scope(Booking).includes(:cleaner, property: :user).order(starts_at: :desc)
      @bookings = @bookings.where(status: @status) if @status.present?
    end

    def show
      @booking = policy_scope(Booking).includes(:cleaner, :tasks, property: :user).find(params[:id])
      authorize @booking
    end
  end
end
