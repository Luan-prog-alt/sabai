module Host
  class BookingsController < ApplicationController
    before_action -> { require_role!(:host) }
    before_action :set_property, only: %i[new create availability bulk]
    before_action :set_booking, only: %i[show cancel review]

    def index
      @properties = policy_scope(Property).with_attached_photo.order(:name, :id)
      @bookings = policy_scope(Booking).includes(:cleaner, :property, :latest_cleaning_start_request)
                                       .order(starts_at: :desc)
      load_overview_calendar
      if turbo_frame_request_id == "overview-calendar"
        render partial: "compact_calendar"
      else
        @overview = HostOverview.new(properties: @properties, bookings: @bookings, today: @today)
      end
    end

    def find_cleaners
      authorize Booking, :create?
      property = policy_scope(Property).order(:id).first
      redirect_to new_host_property_booking_path(property) if property
    end

    def new
      @booking = @property.bookings.build
      authorize @booking, :create?
      selected = params[:search_property_id].presence
      return redirect_to_selected_property if selected && selected != @property.id.to_s

      return render_cleaners_map if request.format.json?

      if turbo_frame_request_id&.match?(/\Acleaning-date-calendar(?:-[0-9]+)?\z/)
        @calendar_frame_id = turbo_frame_request_id
        load_cleaning_calendar
        render partial: "cleaning_calendar"
      else
        load_form_options
      end
    end

    def create
      authorize Booking.new(property: @property), :create?
      @cleaner = User.cleaners.find(params.dig(:booking, :cleaner_id))
      @booking = create_booking
      redirect_to host_booking_path(@booking), notice: t("host.bookings.flashes.requested"), status: :see_other
    rescue ActiveRecord::RecordNotFound
      head :not_found
    rescue ActiveRecord::RecordInvalid => e
      render_invalid_booking(e.record)
    end

    def availability
      authorize Booking.new(property: @property), :create?
      @booking = @property.bookings.build
      @slot = params[:slot].to_s
      return head :bad_request unless @slot.match?(/\A[0-9]+\z/)

      load_search_period
      load_available_cleaners
      render partial: "availability"
    end

    def bulk
      authorize Booking.new(property: @property), :create?
      entries = params.expect(cleanings: [%i[starts_at ends_at cleaner_id note]])
      bookings = BulkCleaningRequest.new(host: current_user, property: @property, entries: entries).call
      flash[:notice] = t("host.bookings.flashes.bulk_sent", count: bookings.size)
      render json: { location: host_bookings_path(anchor: "cleanings") }
    rescue BulkCleaningRequest::Invalid => e
      render json: { message: e.message, index: e.index }, status: :unprocessable_entity
    rescue ActiveRecord::Deadlocked, ActiveRecord::LockWaitTimeout
      render json: { message: t("host.bookings.flashes.bulk_conflict") }, status: :conflict
    end

    def show
      authorize @booking
      return render_map(@booking.property, exact: policy(@booking).precise_location?) if request.format.json?
    end

    def cancel
      authorize @booking, :cancel?
      @booking.cancel!(actor: current_user)
      redirect_to host_booking_path(@booking), notice: t("host.bookings.flashes.cancelled"), status: :see_other
    rescue Booking::InvalidTransition, ActiveRecord::RecordInvalid => e
      message = e.is_a?(ActiveRecord::RecordInvalid) ? e.record.errors.full_messages.to_sentence : e.message
      redirect_to host_booking_path(@booking), alert: message, status: :see_other
    end

    def review
      authorize @booking, :review?
      attributes = params.expect(review: %i[rating comment]).merge(booking: @booking)
      @booking.with_lock { Review.create!(attributes) }
      redirect_to host_booking_path(@booking), notice: t("host.bookings.flashes.review_submitted"), status: :see_other
    rescue ActiveRecord::RecordInvalid => e
      @review = e.record
      render :show, status: :unprocessable_entity
    end

    private

    def load_overview_calendar
      @today = ScheduleClock.today
      @date = overview_calendar_date || @today
      if params[:calendar_property_id].present?
        @calendar_property = @properties.find(params.expect(:calendar_property_id))
      end
      @filter = @calendar_property ? { property_id: @calendar_property.id } : {}
      properties = @calendar_property ? [@calendar_property] : @properties
      @calendar = HostCalendar.new(properties: properties, bookings: @bookings, date: @date)
    end

    def overview_calendar_date(value = params[:calendar_date])
      return unless value.is_a?(String) && value.match?(/\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z/)

      Date.iso8601(value)
    rescue Date::Error
      nil
    end

    def render_map(property, exact:)
      no_store
      render json: MapboxGeocoder.map_for(property, exact: exact) || {}
    end

    # O imóvel do host e os cleaners do entorno, pelo ponto aproximado do bairro de cada um.
    def render_cleaners_map
      no_store
      load_search_period
      cleaners = @searching ? available_cleaners : User.with_complete_cleaner_profile.active
      location = MapboxGeocoder.map_for(@property, exact: false)
      render json: MapPins.around_property(@property, location: location, cleaners: cleaners)
    end

    def set_booking
      @booking = policy_scope(Booking).includes(:property, :cleaner, :tasks).find(params[:id])
    end

    def set_property
      @property = policy_scope(Property).find(params[:property_id])
    end

    def load_form_options
      @properties = policy_scope(Property).order(:name, :id)
      load_search_period
      load_cleaning_calendar
      load_available_cleaners
    end

    def available_cleaners
      User.available_for(@starts_at, @ends_at).with_complete_cleaner_profile
    end

    def load_available_cleaners
      @cleaners = @searching ? available_cleaners : User.none
      completed = Booking.completed.where(cleaner_id: @cleaners.select(:id))
      @completed_counts = completed.group(:cleaner_id).count
      @cleaner_reviews = Review.joins(:booking).merge(completed).includes(:booking).order(created_at: :desc)
                               .group_by { |review| review.booking.cleaner_id }
    end

    def redirect_to_selected_property
      property = policy_scope(Property).find(params[:search_property_id])
      period = params.permit(:starts_at, :ends_at, :cleaning_date, :start_time, :end_time).to_h.compact_blank
      period[:prefill] = "1" if period.any?

      redirect_to new_host_property_booking_path(property, period)
    end

    def local_datetime_value(value)
      User.parse_booking_time(value)&.strftime("%Y-%m-%dT%H:%M")
    end

    def load_search_period
      assign_search_inputs
      window = User.booking_window(@starts_at, @ends_at)
      valid = window && window.first > ScheduleClock.now && window.first <= ScheduleClock.latest
      @searching = search_submitted? && valid
      @invalid_period = search_submitted? && !@searching
    end

    def search_submitted?
      params[:prefill] != "1" && (params.key?(:cleaning_date) || params[:booking].present? ||
        params.values_at(:starts_at, :ends_at).all?(&:present?))
    end

    def assign_search_inputs
      if params.key?(:cleaning_date) && !params[:booking]
        @cleaning_date, @start_time, @end_time = params.permit(:cleaning_date, :start_time, :end_time)
                                                       .values_at(:cleaning_date, :start_time, :end_time)
        @starts_at = search_datetime(@cleaning_date, @start_time)
        @ends_at = search_datetime(@cleaning_date, @end_time)
      else
        @starts_at = local_datetime_value(params.dig(:booking, :starts_at) || params[:starts_at])
        @ends_at = local_datetime_value(params.dig(:booking, :ends_at) || params[:ends_at])
        @cleaning_date, @start_time = @starts_at&.split("T")
        @end_time = @ends_at&.split("T")&.last
      end
    end

    def search_datetime(date, time)
      return unless date.is_a?(String) && date.match?(/\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z/)
      return unless time.is_a?(String) && time.match?(/\A(?:[01][0-9]|2[0-3]):[0-5][0-9]\z/)

      "#{Date.iso8601(date)}T#{time}"
    rescue Date::Error
      nil
    end

    def load_cleaning_calendar
      @schedule_now = ScheduleClock.now
      @schedule_latest = ScheduleClock.latest
      selected = overview_calendar_date || overview_calendar_date(@cleaning_date) || @schedule_now.to_date
      @picker_month = selected.clamp(@schedule_now.to_date, @schedule_latest.to_date).beginning_of_month
      @cleaning_calendar = HostCalendar.new(properties: [@property], bookings: policy_scope(Booking),
                                            date: @picker_month)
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
        booking.errors.add(:cleaner, t("host.bookings.flashes.cleaner_unavailable"))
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
