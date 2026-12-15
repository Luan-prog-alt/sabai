# The encrypted Rails session holds a small selection per form, never message or reply text.
class AssistantConversation
  KEY = :assistant_conversations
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

  def record(question)
    return unless @key

    outcome = question.result.outcome
    return if outcome == :blocked

    saved = entries.select { |_, entry| fresh?(entry) }
    previous = saved.delete(@key) if %i[social clarification].include?(outcome)
    selection = previous&.fetch("selection") || question.context_selection || {}
    saved[@key] = { "identity" => @identity, "at" => previous&.fetch("at") || Time.current.to_i,
                    "selection" => selection.merge("locale" => question.locale.to_s) }
    @session[KEY] = saved.to_a.last(LIMIT).to_h
  end

  private

  def entries
    @session[KEY].is_a?(Hash) ? @session[KEY] : {}
  end

  def fresh?(entry)
    entry.is_a?(Hash) && entry["identity"] == @identity && entry["selection"].is_a?(Hash) &&
      entry["at"].is_a?(Integer) && entry["at"].between?(TTL.ago.to_i, Time.current.to_i)
  end
end
