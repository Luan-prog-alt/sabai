module Host
  class CalendarsController < ApplicationController
    before_action -> { require_role!(:host) }

    def show
      authorize Property, :index?
      @properties = policy_scope(Property).order(:name, :id)
      @selected_properties, @filter = selected_properties
      @today = ScheduleClock.today
      @date = requested_date || @today
      @calendar = HostCalendar.new(properties: @selected_properties, bookings: policy_scope(Booking), date: @date)
    end

    private

    def selected_properties
      if params.key?(:property_ids)
        ids = params.expect(property_ids: []).compact_blank.uniq
        properties = @properties.find(ids).sort_by { |property| [property.name, property.id] }
        [properties, { property_ids: ids.presence || [""] }]
      elsif params[:property_id].present?
        property = @properties.find(params.expect(:property_id))
        [[property], { property_id: property.id }]
      else
        [@properties.to_a, {}]
      end
    end

    def requested_date
      value = params[:date]
      return unless value.is_a?(String) && value.match?(/\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z/)

      Date.iso8601(value)
    rescue Date::Error
      nil
    end
  end
end
