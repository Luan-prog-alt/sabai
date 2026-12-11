module Host
  module PropertiesHelper
    def property_clock_value(minutes)
      return if minutes.nil?

      hours, remainder = minutes.divmod(60)
      format("%<hours>02d:%<minutes>02d", hours: hours, minutes: remainder)
    end

    def host_property_thumbnail(photo, tour)
      return rails_blob_path(photo, expires_in: 15.minutes) if photo

      KuulaTour.cover_url(tour) if tour
    end

    def existing_property_preview(property)
      return unless property.persisted? && !property.changed? && property.area_point

      latitude, longitude = property.area_point.map(&:to_f)
      return unless latitude.between?(-90, 90) && longitude.between?(-180, 180)

      { coordinates: [longitude, latitude], precision: "approximate_neighborhood" }
    end
  end
end
