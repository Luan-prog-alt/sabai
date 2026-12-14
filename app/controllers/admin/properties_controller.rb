module Admin
  class PropertiesController < BaseController
    STATS = "properties.*, " \
            "(SELECT COUNT(*) FROM bookings WHERE bookings.property_id = properties.id) AS bookings_count, " \
            "(SELECT COUNT(*) FROM bookings WHERE bookings.property_id = properties.id " \
            "AND bookings.status = 'completed') AS completed_count".freeze

    def index
      authorize Property, :admin_index?
      @properties = policy_scope(Property).includes(:user).select(STATS).order(:name)
    end
  end
end
