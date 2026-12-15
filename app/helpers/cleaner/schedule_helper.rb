module Cleaner
  module ScheduleHelper
    def cleaner_schedule_day_label(day, count)
      [l(day, format: :weekday_long_day_month), (I18n.t("cleaner.schedule.day_label_today") if day == @today),
       (I18n.t("cleaner.schedule.day_label_selected") if day == @selected_day),
       I18n.t("cleaner.schedule.day_cleanings_count", count: count)].compact.join(", ")
    end

    def cleaner_booking_duration(booking)
      minutes = ((booking.ends_at - booking.starts_at) / 60).round
      hours, remainder = minutes.divmod(60)
      return I18n.t("cleaner.schedule.duration.minutes_only", minutes: remainder) if hours.zero?
      return I18n.t("cleaner.schedule.duration.hours_only", hours: hours) if remainder.zero?

      I18n.t("cleaner.schedule.duration.hours_and_minutes", hours: hours, minutes: remainder)
    end

    def cleaner_booking_status(booking)
      return I18n.t("cleaner.schedule.confirmed_status") if booking.accepted? && !booking.cleaning_ended?

      booking_status_label(booking)
    end

    def cleaner_booking_destination(booking)
      return booking.property.neighborhood unless policy(booking).precise_location?

      booking.property.short_street_address.presence || booking.property.neighborhood
    end

    def cleaner_booking_destination_area(booking)
      return unless policy(booking).precise_location?
      return if booking.property.short_street_address.blank?

      booking.property.neighborhood
    end
  end
end
