module Admin
  class DashboardController < BaseController
    def show
      authorize :dashboard, :show?
    end
  end
end
