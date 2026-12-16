module AssistantsHelper
  def assistant_briefing_locale
    selected_locale || AssistantLanguage.interface_locale(request.get_header("HTTP_ACCEPT_LANGUAGE"))
  end

  def opportunity_map_location(entries, locale:)
    pins = entries.filter_map.with_index(1) do |entry, number|
      next unless entry.coordinates

      kind = t("sabai_chat.opportunity_map.#{entry.kind}", locale: locale)
      { kind: entry.kind, number: number, coordinates: entry.coordinates, label: "#{number}. #{kind}" }
    end
    return if pins.empty?

    { coordinates: pins.first.fetch(:coordinates), precision: MapPins::APPROXIMATE, pins: pins }
  end

  def workspace_assistant_id(user)
    # A permanent element and its stream targets must belong to one login and QA session.
    session_key = session.enabled? ? (session[:workspace_assistant_key] ||= SecureRandom.hex(8)) : "preview"
    ["workspace-assistant", user.role, user.id, impersonation&.id || "direct", session_key].join("-")
  end
end
