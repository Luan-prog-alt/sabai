module Users
  class RegistrationsController < Devise::RegistrationsController
    PUBLIC_ROLES = %w[host cleaner].freeze

    # Conta com limpezas não pode ser apagada: os bookings guardam o histórico de host e cleaner.
    def destroy
      super
    rescue ActiveRecord::DeleteRestrictionError
      redirect_to edit_user_registration_path, alert: "Accounts with cleanings cannot be removed.", status: :see_other
    end

    private

    # O role nunca entra por permit: só host ou cleaner, escolhido da lista fechada.
    def sign_up_params
      params.require(:user)
            .permit(:email, :password, :password_confirmation, :name, :bio, :neighborhoods, :price_per_cleaning)
            .merge(role: public_role)
    end

    def public_role
      PUBLIC_ROLES.include?(params.dig(:user, :role)) ? params.dig(:user, :role) : "host"
    end
  end
end
