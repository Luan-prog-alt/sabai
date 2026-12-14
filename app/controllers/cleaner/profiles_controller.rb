module Cleaner
  class ProfilesController < ApplicationController
    before_action :require_cleaner

    def edit
      @user = current_user
      authorize @user, :update_profile?
      load_reviews
    end

    def update
      @user = current_user
      authorize @user, :update_profile?

      if @user.update(profile_params)
        redirect_to edit_cleaner_profile_path, notice: "Profile updated."
      else
        load_reviews
        render :edit, status: :unprocessable_entity
      end
    end

    private

    def load_reviews
      @reviews = @user.reviews.order(created_at: :desc, id: :desc).load
      @average_rating = @user.average_rating if @reviews.any?
    end

    def require_cleaner
      require_role!(:cleaner)
    end

    def profile_params
      params.require(:user).permit(:name, :bio, :neighborhoods, :price_per_cleaning)
    end
  end
end
