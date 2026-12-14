class ApplicationController < ActionController::Base
  include Pundit::Authorization

  rescue_from Pundit::NotAuthorizedError, with: :user_not_authorized

  before_action :authenticate_user!
  # Sem tarefa agendada no servidor: as filas são limpas quando alguém logado abre uma página.
  before_action :close_expired_schedule, if: :user_signed_in?

  after_action :verify_authorized, unless: -> { skip_pundit? || action_name == "index" }
  after_action :verify_policy_scoped, if: -> { action_name == "index" && !skip_pundit? }

  private

  def close_expired_schedule
    ExpiredSchedule.close!
  end

  # Devise chama este método depois do login e do cadastro.
  def after_sign_in_path_for(resource)
    stored_location_for(resource) || role_home_path(resource)
  end

  # A área inicial de cada perfil.
  def role_home_path(user)
    if user.admin?
      admin_root_path
    elsif user.cleaner?
      cleaner_bookings_path
    else
      host_bookings_path
    end
  end

  # Páginas públicas, sem registro para autorizar: a landing e o chat dela. Pelo caminho completo,
  # para um controller de mesmo nome dentro de um namespace não herdar a exceção.
  def skip_pundit?
    devise_controller? || %w[pages visitor_chats].include?(controller_path)
  end

  def require_role!(role)
    return if current_user.public_send("#{role}?")

    redirect_to root_path, alert: "You are not authorized to access this page."
  end

  def user_not_authorized
    redirect_to root_path, alert: "You are not authorized to perform this action."
  end
end
