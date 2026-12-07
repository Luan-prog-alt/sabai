module Admin
  class BaseController < ApplicationController
    before_action :require_admin

    private

    def require_admin
      require_role!(:admin)
    end
  end
end
