module Cleaner
  class ConfirmationsController < ApplicationController
    include BookingSchedule

    before_action :require_cleaner

    def show
      @booking = scheduled_bookings.includes(property: { photo_attachments: :blob }).find(params[:id])
      authorize @booking
      @service_day = @booking.starts_at.to_date
      @day_bookings = bookings_during(@service_day..@service_day)
      no_store
    end
  end
end
