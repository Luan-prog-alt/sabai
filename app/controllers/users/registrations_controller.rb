module Users
  class RegistrationsController < Devise::RegistrationsController
    PUBLIC_ROLES = %w[host cleaner].freeze
    INVALID_ROLE_MESSAGE = "Choose Host or Cleaner to create an account.".freeze

    prepend_before_action :validate_public_role, only: :create

    # Um link de convite pode chegar com o perfil já escolhido (?role=host). Só vale host ou cleaner,
    # e a pessoa ainda confere e pode trocar antes de criar a conta.
    def new
      super { |user| user.role = params[:role] if PUBLIC_ROLES.include?(params[:role]) }
    end

    # Conta com limpezas não pode ser apagada: os bookings guardam o histórico de host e cleaner.
    def destroy
      super
    rescue ActiveRecord::DeleteRestrictionError
      redirect_to edit_user_registration_path, alert: "Accounts with cleanings cannot be removed.", status: :see_other
    end

    private

    # O role não entra por permit e precisa ser escolhido entre as opções públicas.
    def sign_up_params
      params.require(:user)
            .permit(:email, :password, :password_confirmation, :name)
            .merge(role: public_role)
    end

    def public_role
      params.dig(:user, :role)
    end

    def validate_public_role
      return if params[:user].is_a?(ActionController::Parameters) && PUBLIC_ROLES.include?(params.dig(:user, :role))

      build_resource
      resource.errors.add(:role, INVALID_ROLE_MESSAGE)
      clean_up_passwords(resource)
      set_minimum_password_length
      render :new, status: :unprocessable_entity
    end
  end
end
