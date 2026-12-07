module Users
  class RegistrationsController < Devise::RegistrationsController
    private

    def sign_up_params
      permitted = params.require(:user).permit(
        :email, :password, :password_confirmation, :role, :name, :bio, :neighborhoods, :price_per_cleaning
      )
      permitted[:role] = "host" unless %w[host cleaner].include?(permitted[:role])
      permitted
    end
  end
end
