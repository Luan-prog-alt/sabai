module AssistantsHelper
  def workspace_assistant_id(user)
    # A permanent element and its stream targets must belong to one login and QA session.
    session_key = session.enabled? ? (session[:workspace_assistant_key] ||= SecureRandom.hex(8)) : "preview"
    ["workspace-assistant", user.role, user.id, impersonation&.id || "direct", session_key].join("-")
  end
end
