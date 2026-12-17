# The encrypted Rails session holds a small selection per form, never message or reply text.
class AssistantConversation
  KEY = :assistant_conversations
  REPLACEMENTS_KEY = :assistant_seen_replacements
  TTL = 30.minutes
  LIMIT = 3
  TOKEN = /\A[0-9a-f]{24}\z/

  def initialize(session, identity:, surface:, token:)
    @session = session
    @identity = identity
    @key = "#{surface}:#{token}" if token.is_a?(String) && TOKEN.match?(token)
  end

  def current
    return unless @key

    entry = entries[@key]
    entry["selection"] if fresh?(entry)
  end

  def seen_replacements
    history = replacement_history
    # Older sessions counted a rendered offer as seen, even when the host never decided.
    unanswered = entries.values.filter_map do |entry|
      next unless entry["identity"] == @identity

      offer = entry.dig("selection", "replacement_offer")
      offer["booking_id"] if offer&.fetch("proactive", false)
    end
    (Array(history["ids"]) - unanswered) | Array(history["decisions"])
  end

  def prepared_replacement(cancellation_id)
    fresh_entries.values.reverse_each do |entry|
      offer = entry.dig("selection", "replacement_offer")
      return offer if offer&.fetch("booking_id") == cancellation_id
    end
    nil
  end

  def present_replacement(booking_id, offer, locale:)
    return unless @key

    return remember_replacement(booking_id) unless offer

    selection = (current || {}).merge("replacement_offer" => offer.merge("proactive" => true), "locale" => locale.to_s)
    save_selection(fresh_entries, selection, Time.current.to_i)
  end

  def take_replacement_offer(nonce)
    selection = current
    offer = selection&.fetch("replacement_offer", nil)
    return unless offer && offer["nonce"] == nonce

    entries[@key]["selection"] = selection.except("replacement_offer")
    @session[KEY] = entries
    remember_replacement(offer.fetch("booking_id"), decided: true)
    offer
  end

  def record(question)
    return unless @key

    outcome = question.result.outcome
    return if outcome == :blocked

    saved = fresh_entries
    previous = saved.delete(@key) if %i[social clarification].include?(outcome)
    selection = previous&.fetch("selection") || question.context_selection || {}
    save_selection(saved, selection.merge("locale" => question.locale.to_s), previous&.fetch("at") || Time.current.to_i)
  end

  private

  def replacement_history
    stored = @session[REPLACEMENTS_KEY]
    stored.is_a?(Hash) && stored["identity"] == @identity ? stored : {}
  end

  def remember_replacement(id, decided: false)
    history = replacement_history
    ids = (Array(history["ids"]) | [id]).last(20)
    decisions = Array(history["decisions"])
    decisions = (decisions | [id]).last(20) if decided
    @session[REPLACEMENTS_KEY] = { "identity" => @identity, "ids" => ids, "decisions" => decisions }
  end

  def fresh_entries
    entries.select { |_, entry| fresh?(entry) }
  end

  def save_selection(saved, selection, at)
    saved[@key] = { "identity" => @identity, "at" => at, "selection" => selection }
    @session[KEY] = saved.to_a.last(LIMIT).to_h
  end

  def entries
    @session[KEY].is_a?(Hash) ? @session[KEY] : {}
  end

  def fresh?(entry)
    entry.is_a?(Hash) && entry["identity"] == @identity && entry["selection"].is_a?(Hash) &&
      entry["at"].is_a?(Integer) && entry["at"].between?(TTL.ago.to_i, Time.current.to_i)
  end
end
