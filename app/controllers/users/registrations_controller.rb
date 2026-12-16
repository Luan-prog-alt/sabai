module Users
  class RegistrationsController < Devise::RegistrationsController
    include Cleaner::ProfilePage

    PUBLIC_ROLES = %w[host cleaner].freeze
    INVALID_ROLE_MESSAGE = "Choose Host or Cleaner to create an account.".freeze

    prepend_before_action :validate_public_role, only: :create

    # Um link de convite pode chegar com o perfil já escolhido (?role=host). Só vale host ou cleaner,
    # e a pessoa ainda confere e pode trocar antes de criar a conta.
    def new
      super { |user| user.role = params[:role] if PUBLIC_ROLES.include?(params[:role]) }
    end

    # Host e cleaner editam e-mail e senha na própria página de perfil.
    def edit
      return redirect_to(account_settings_path) if resource.host? || resource.cleaner?

      super
    end

    def update
      super do |account_user|
        load_profile_availability(current_user) if account_user.cleaner? && account_user.errors.any?
      end
    end

    # Conta com limpezas não pode ser apagada: os bookings guardam o histórico de host e cleaner.
    def destroy
      super
    rescue ActiveRecord::DeleteRestrictionError
      # Direto para o perfil: um segundo redirecionamento perderia o aviso.
      redirect_to account_settings_path, alert: "Accounts with cleanings cannot be removed.", status: :see_other
    end

    private

    def after_update_path_for(resource)
      resource.host? || resource.cleaner? ? account_settings_path : super
    end

    def account_settings_path
      return edit_host_profile_path(anchor: "account") if resource.host?
      return edit_cleaner_profile_path(anchor: "account") if resource.cleaner?

      edit_user_registration_path
    end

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
