module Admin
  class HostsController < BaseController
    STATS = "users.*, " \
            "(SELECT COUNT(*) FROM properties WHERE properties.user_id = users.id) AS properties_count, " \
            "(SELECT COUNT(*) FROM bookings JOIN properties ON properties.id = bookings.property_id " \
            "WHERE properties.user_id = users.id) AS bookings_count, " \
            "(SELECT COUNT(*) FROM bookings JOIN properties ON properties.id = bookings.property_id " \
            "WHERE properties.user_id = users.id AND bookings.status = 'completed') AS completed_count".freeze

    def index
      authorize User, :admin_index?
      @hosts = policy_scope(User).where(role: :host).select(STATS).order(:created_at)
    end
  end
end
