module Cleaner
  class ProfilesController < ApplicationController
    before_action :require_cleaner

    def edit
      @user = current_user
      authorize @user, :update_profile?
    end

    def update
      @user = current_user
      authorize @user, :update_profile?

      if @user.update(profile_params)
        redirect_to edit_cleaner_profile_path, notice: "Profile updated."
      else
        render :edit, status: :unprocessable_entity
      end
    end

    private

    def require_cleaner
      require_role!(:cleaner)
    end

    def profile_params
      params.require(:user).permit(:name, :bio, :neighborhoods, :price_per_cleaning)
    end
  end
end
