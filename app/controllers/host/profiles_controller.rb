module Host
  # Perfil do host: nome, contato, endereço e documentos, na mesma página do acesso à conta. E-mail e senha
  # não passam por aqui: o form de conta envia para o Devise, que o "entrar como" do admin não alcança.
  class ProfilesController < ApplicationController
    before_action :require_host

    def edit
      @user = current_user
      authorize @user, :update_host_profile?
      @verified_host = @user.verified_host?
      @account_user = current_user
    end

    def update
      @user = current_user
      authorize @user, :update_host_profile?
      # Antes do update: num envio recusado, o selo segue o que está gravado, não o arquivo rejeitado.
      @verified_host = @user.verified_host?

      if @user.update_profile(profile_params)
        redirect_to edit_host_profile_path, notice: t("host.profile_page.updated_flash")
      else
        # Outro objeto para o form de conta: os erros do perfil não aparecem nele.
        @account_user = User.find(@user.id)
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
                                   :profile_photo_upload, :remove_profile_photo,
                                   :rg_number, :cpf_number, :passport_number, *User::HOST_DOCUMENTS)
    end
  end
end
