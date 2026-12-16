module Host
  # Perfil do host: nome, contato, endereço e documentos. O e-mail aparece só para leitura: trocar
  # e-mail e senha continua na tela da conta (Devise), que o "entrar como" do admin não alcança.
  class ProfilesController < ApplicationController
    before_action :require_host

    def edit
      @user = current_user
      authorize @user, :update_host_profile?
    end

    def update
      @user = current_user
      authorize @user, :update_host_profile?

      if @user.update(profile_params)
        redirect_to edit_host_profile_path, notice: t("host.profile_page.updated_flash")
      else
        render :edit, status: :unprocessable_entity
      end
    end

    private

    def require_host
      require_role!(:host)
    end

    # Campo de arquivo vazio não vem no params, então um documento já guardado só muda com um envio novo.
    def profile_params
      params.require(:user).permit(:name, :phone, :address, :postal_code,
                                   :rg_number, :cpf_number, :passport_number, *User::HOST_DOCUMENTS)
    end
  end
end
