module Cleaner
  class SchedulesController < ApplicationController
    include BookingSchedule

    before_action :require_cleaner

    def show
      authorize Booking, :index?
      @today = Time.zone.today
      @selected_day = requested_day || @today
      week = @selected_day.all_week
      @week_days = week.to_a
      @bookings_by_day = bookings_during(week).group_by { |booking| booking.starts_at.to_date }
    end

    private

    def requested_day
      value = params[:date]
      return unless value.is_a?(String) && value.match?(/\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z/)

      Date.iso8601(value)
    rescue Date::Error
      nil
    end
  end
end
