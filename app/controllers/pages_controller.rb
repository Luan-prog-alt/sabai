class PagesController < ApplicationController
  skip_before_action :authenticate_user!, only: [:home]

  # Quem já entrou vai direto para a própria área; a home é só para visitantes.
  def home
    return unless user_signed_in?

    flash.keep
    redirect_to role_home_path(current_user)
  end
end
