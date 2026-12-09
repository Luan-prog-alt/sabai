module Admin
  class DashboardController < BaseController
    def show
      authorize :dashboard, :show?
      @overview = PlatformOverview.new(
        users: policy_scope(User),
        properties: policy_scope(Property),
        bookings: policy_scope(Booking)
      )
    end
  end
end
