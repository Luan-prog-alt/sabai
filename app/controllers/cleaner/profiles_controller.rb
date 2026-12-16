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
        @account_user = User.find(@user.id)
        load_profile_availability
        render :edit, status: :unprocessable_entity
      end
    end

    private

    def require_cleaner
      require_role!(:cleaner)
    end

    def profile_params
      submitted = params.require(:user)
      fields = %i[name bio neighborhoods price_per_cleaning profile_photo_upload remove_profile_photo]
      unless impersonation
        fields += %i[address postal_code rg_number cpf_number passport_number]
        # Aceita só arquivos enviados pelo dono, sem referências a blobs existentes.
        fields += User::HOST_DOCUMENTS.select { |name| submitted[name].is_a?(ActionDispatch::Http::UploadedFile) }
      end
      submitted.permit(*fields)
    end
  end
end
