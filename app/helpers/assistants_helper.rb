module AssistantsHelper
  def assistant_briefing_locale
    preferred = request.get_header("HTTP_ACCEPT_LANGUAGE").to_s.split(",").first.to_s.split(";").first.to_s.strip
    I18n.locale == :'pt-BR' || preferred.match?(/\Apt(?:-|\z)/i) ? :'pt-BR' : :en
  end

  def workspace_assistant_id(user)
    # A permanent element and its stream targets must belong to one login and QA session.
    session_key = session.enabled? ? (session[:workspace_assistant_key] ||= SecureRandom.hex(8)) : "preview"
    ["workspace-assistant", user.role, user.id, impersonation&.id || "direct", session_key].join("-")
  end
end
