class ApplicationController < ActionController::Base
  include Pundit::Authorization

  IMPERSONATION_KEY = "impersonation_id".freeze
  IMPERSONATOR_KEY = "impersonator_salt".freeze
  LOCALE_COOKIE = :locale

  rescue_from Pundit::NotAuthorizedError, with: :user_not_authorized
  helper_method :impersonation, :selected_locale

  around_action :switch_locale
  before_action :authenticate_user!
  before_action :keep_impersonation_in_bounds, if: -> { session[IMPERSONATION_KEY] }
  # Sem tarefa agendada no servidor: as filas são limpas quando alguém logado abre uma página.
  before_action :close_expired_schedule, if: :user_signed_in?

  after_action :verify_authorized, unless: -> { skip_pundit? || action_name == "index" }
  after_action :verify_policy_scoped, if: -> { action_name == "index" && !skip_pundit? }

  private

  def switch_locale(&)
    I18n.with_locale(resolved_locale, &)
  end

  def resolved_locale
    selected_locale || I18n.default_locale
  end

  def selected_locale
    normalize_locale(cookies[LOCALE_COOKIE])
  end

  def normalize_locale(value)
    return unless value.is_a?(String) || value.is_a?(Symbol)

    candidate = value.to_s.strip
    I18n.available_locales.find { |locale| locale.to_s == candidate }
  end

  def close_expired_schedule
    ExpiredSchedule.close!
  end

  # O uso em andamento da conta de outra pessoa por um admin (painel de QA), ou nil.
  def impersonation
    return @impersonation if defined?(@impersonation)
    return @impersonation = nil unless session[IMPERSONATION_KEY] && current_user

    @impersonation = Impersonation.open.find_by(id: session[IMPERSONATION_KEY], user: current_user)
  end

  # A marca na sessão só vale com o registro aberto, um admin que ainda é admin, dentro do prazo e fora
  # das telas da conta: e-mail, senha e exclusão continuam só com o dono. Na dúvida, a sessão é encerrada.
  def keep_impersonation_in_bounds
    return end_test_session unless current_user

    if impersonation.nil? || !impersonation.admin&.admin?
      end_test_session
      redirect_to new_user_session_path, alert: "The test session is no longer valid. Sign in again."
    elsif devise_controller? && controller_name == "sessions" && action_name == "destroy"
      end_test_session
      redirect_to new_user_session_path, notice: "Signed out."
    elsif !impersonation.active?
      leave_after_deadline
    elsif devise_controller?
      redirect_to role_home_path(current_user), alert: "Account settings stay with the owner while you test."
    end
  end

  def leave_after_deadline
    message = "The test session ended after #{Impersonation::DURATION.inspect}."
    return redirect_to(admin_qa_path, notice: message) if leave_impersonation

    redirect_to new_user_session_path, alert: message
  end

  # Fecha o registro e devolve a sessão ao admin só com a prova de que ela é dele: o mesmo admin, a mesma
  # senha de quando entrou e pouco depois do prazo. Sem isso, a sessão termina. Devolve se voltou.
  def leave_impersonation
    admin = impersonation&.admin
    back = admin&.admin? && Time.current <= impersonation.expires_at + Impersonation::RETURN_GRACE &&
           ActiveSupport::SecurityUtils.secure_compare(session[IMPERSONATOR_KEY].to_s, admin.authenticatable_salt.to_s)
    end_test_session
    bypass_sign_in(admin) if back
    back
  end

  # Encerra sem o logout do Devise: ele apagaria o "lembrar de mim" do dono da conta em todos os aparelhos.
  def end_test_session
    Impersonation.open.find_by(id: session[IMPERSONATION_KEY])&.finish!
    @impersonation = nil
    cookies.delete(:remember_user_token)
    reset_session
  end

  # O perfil de quem abriu a página, para a contagem de visitas. Só o papel, nunca a pessoa.
  # Admin e sessão de teste ficam de fora das visitas por página.
  def append_info_to_payload(payload)
    super
    payload[:sabai_role] = page_view_role
  rescue StandardError
    nil
  end

  def page_view_role
    return "visitor" unless user_signed_in?
    return if session[IMPERSONATION_KEY] || current_user.admin?

    current_user.role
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

  # Páginas públicas, sem registro para autorizar: a landing, o chat dela e a troca de idioma.
  # Pelo caminho completo, para um controller de mesmo nome dentro de um namespace não herdar a exceção.
  def skip_pundit?
    devise_controller? || %w[pages visitor_chats home_two locales].include?(controller_path)
  end

  def require_role!(role)
    return if current_user.public_send("#{role}?")

    redirect_to root_path, alert: "You are not authorized to access this page."
  end

  def user_not_authorized
    redirect_to root_path, alert: "You are not authorized to perform this action."
  end
end
