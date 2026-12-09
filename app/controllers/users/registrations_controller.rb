module Users
  class RegistrationsController < Devise::RegistrationsController
    # Conta com limpezas não pode ser apagada: os bookings guardam o histórico de host e cleaner.
    def destroy
      super
    rescue ActiveRecord::DeleteRestrictionError
      redirect_to edit_user_registration_path, alert: "Accounts with cleanings cannot be removed.", status: :see_other
    end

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
