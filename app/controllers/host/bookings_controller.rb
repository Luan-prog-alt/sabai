module Host
  class BookingsController < ApplicationController
    before_action :require_host
    before_action :set_property, only: %i[new create]
    before_action :set_booking, only: %i[show cancel review]

    def index
      @properties = policy_scope(Property).order(:name)
      @bookings = policy_scope(Booking).includes(:cleaner, :property, :latest_cleaning_start_request)
                                       .order(starts_at: :desc)
    end

    def find_cleaners
      authorize Booking, :create?
      property = policy_scope(Property).order(:id).first
      redirect_to new_host_property_booking_path(property) if property
    end

    def new
      @booking = @property.bookings.build
      authorize @booking, :create?
      if params[:search_property_id].present? && params[:search_property_id] != @property.id.to_s
        return redirect_to_selected_property
      end

      return render_map(@property, exact: false) if request.format.json?

      load_form_options
    end

    def create
      authorize Booking.new(property: @property), :create?
      @cleaner = User.cleaners.find(params.dig(:booking, :cleaner_id))
      @booking = create_booking
      redirect_to host_booking_path(@booking), notice: "Cleaning requested.", status: :see_other
    rescue ActiveRecord::RecordNotFound
      head :not_found
    rescue ActiveRecord::RecordInvalid => e
      render_invalid_booking(e.record)
    end

    def show
      authorize @booking
      return render_map(@booking.property, exact: policy(@booking).precise_location?) if request.format.json?
    end

    def cancel
      authorize @booking, :cancel?
      @booking.cancel!
      redirect_to host_booking_path(@booking), notice: "Booking cancelled.", status: :see_other
    rescue Booking::InvalidTransition, ActiveRecord::RecordInvalid => e
      message = e.is_a?(ActiveRecord::RecordInvalid) ? e.record.errors.full_messages.to_sentence : e.message
      redirect_to host_booking_path(@booking), alert: message, status: :see_other
    end

    def review
      authorize @booking, :review?
      attributes = params.expect(review: %i[rating comment]).merge(booking: @booking)
      @booking.with_lock { Review.create!(attributes) }
      redirect_to host_booking_path(@booking), notice: "Review submitted.", status: :see_other
    rescue ActiveRecord::RecordInvalid => e
      @review = e.record
      render :show, status: :unprocessable_entity
    end

    private

    def render_map(property, exact:)
      no_store
      render json: MapboxGeocoder.locate(property, exact: exact) || {}
    end

    def require_host
      require_role!(:host)
    end

    def set_booking
      @booking = policy_scope(Booking).includes(:property, :cleaner, :tasks).find(params[:id])
    end

    def set_property
      @property = policy_scope(Property).find(params[:property_id])
    end

    def load_form_options
      @properties = policy_scope(Property).order(:name, :id)
      @starts_at = local_datetime_value(params.dig(:booking, :starts_at) || params[:starts_at])
      @ends_at = local_datetime_value(params.dig(:booking, :ends_at) || params[:ends_at])
      @cleaners = User.available_for(@starts_at, @ends_at)
      @completed_counts = Booking.completed.where(cleaner_id: @cleaners.select(:id)).group(:cleaner_id).count
      @cleaner_reviews = Review.joins(:booking)
                               .merge(Booking.completed.where(cleaner_id: @cleaners.select(:id)))
                               .includes(:booking).order(created_at: :desc)
                               .group_by { |review| review.booking.cleaner_id }
    end

    def redirect_to_selected_property
      property = policy_scope(Property).find(params[:search_property_id])
      period = params.permit(:starts_at, :ends_at).to_h
      period = {} unless User.booking_window(period[:starts_at], period[:ends_at])

      redirect_to new_host_property_booking_path(property, period)
    end

    def local_datetime_value(value)
      User.parse_booking_time(value)&.strftime("%Y-%m-%dT%H:%M")
    end

    def booking_params
      params.require(:booking).permit(:property_id, :cleaner_id, :starts_at, :ends_at, :note)
    end

    def create_booking
      attributes = booking_params
      if User.available_for(attributes[:starts_at], attributes[:ends_at]).exists?(id: @cleaner.id)
        Booking.request!(host: current_user, cleaner: @cleaner, property: @property, attributes: attributes)
      else
        booking = @property.bookings.build(attributes.except(:cleaner_id))
        booking.errors.add(:cleaner, "is not available for this time")
        raise ActiveRecord::RecordInvalid, booking
      end
    end

    def render_invalid_booking(booking)
      @booking = booking
      load_form_options
      render :new, status: :unprocessable_entity
    end
  end
end
