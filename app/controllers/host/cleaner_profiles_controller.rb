module Host
  class CleanerProfilesController < ApplicationController
    include ::Cleaner::ProfilePage

    before_action -> { require_role!(:host) }

    def show
      policy_scope(Property).find(params[:property_id])
      @user = User.with_complete_cleaner_profile.active.find(params[:id])
      authorize @user, :view_cleaner_profile?
      load_profile_reviews
      @service_areas = @user.service_areas.order(:state, :city, :neighborhood)

      render "cleaner/profiles/show"
    end
  end
end
