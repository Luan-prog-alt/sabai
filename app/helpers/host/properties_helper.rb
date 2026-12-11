module Host
  module PropertiesHelper
    def host_property_thumbnail(photo, tour)
      return rails_blob_path(photo, expires_in: 15.minutes) if photo

      KuulaTour.cover_url(tour) if tour
    end
  end
end
