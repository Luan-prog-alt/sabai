module Cleaner
  class ProfilesController < ApplicationController
    include ProfilePage

    before_action :require_cleaner

    def show
      @user = current_user
      authorize @user, :update_profile?
      load_profile_reviews
      load_profile_availability
      @service_areas = @user.service_areas.order(:state, :city, :neighborhood)
    end

    def edit
      @user = current_user
      authorize @user, :update_profile?
      load_profile_availability
    end

    def update
      @user = current_user
      authorize @user, :update_profile?

      if @user.update_profile(profile_params)
        redirect_to edit_cleaner_profile_path, notice: t("cleaner.profile.updated_flash")
      else
        load_profile_availability
        render :edit, status: :unprocessable_entity
      end
    end

    private

    def require_cleaner
      require_role!(:cleaner)
    end

    def profile_params
      params.require(:user).permit(:name, :bio, :neighborhoods, :price_per_cleaning,
                                   :profile_photo_upload, :remove_profile_photo)
    end
  end
end
