# Uma pergunta ao assistente de ajuda, de turno único: nada é gravado e nada sai da aplicação.
# O assistente só conhece a ajuda do perfil de quem pergunta (FaqRetriever). Dado de usuário,
# de booking, de mensagem ou de ticket nunca entra aqui, então não há o que vazar de outra pessoa.
class AssistantQuestion
  MIN_LENGTH = 3
  MAX_LENGTH = 500
  SUBJECT_PREFIX = "Assistant: ".freeze

  # Na ordem de prioridade: "quero reclamar de um erro" é uma reclamação.
  INTENTS = {
    "complaint" => /reclam|complain|pessim|horrivel|absurd|inaceitavel|terrible|awful|unacceptable/,
    "failure" => /\b(?:erros?|errors?|bugs?|falha|failure|broken|crash\w*|trav\w+|quebr\w+)\b|
                  nao\s+(?:funciona|abre|carrega|consigo)|not\s+working|
                  (?:doesn'?t|does\s+not|won'?t)\s+(?:work|open|load)/x,
    "suggestion" => /sugest|suggest|seria\s+bom|poderia\s+ter|melhoria|ideia|\bidea\b|would\s+be\s+(?:nice|great)/
  }.freeze

  Result = Data.define(:outcome, :sources, :guard_reason)

  attr_reader :text

  def initialize(user, text)
    @user = user
    # Só texto, como na busca: assistant[question][]=x vira pergunta vazia.
    @text = (text.is_a?(String) ? text : "").scrub("").delete("\u0000").squish.first(MAX_LENGTH)
  end

  def valid?
    (user.host? || user.cleaner?) && text.length >= MIN_LENGTH
  end

  # :blocked (dado pessoal na pergunta), :answered (achou na ajuda) ou :no_match (fora da ajuda).
  def result
    @result ||= answer.tap { |found| announce(found) }
  end

  # O ticket sugerido sai preenchido com a pergunta, e a pessoa edita antes de enviar.
  # Pergunta bloqueada não é repetida: o formulário sai em branco.
  def ticket_subject
    result.outcome == :blocked ? "" : "#{SUBJECT_PREFIX}#{text}".truncate(SupportTicket::SUBJECT_LENGTH)
  end

  def ticket_body
    result.outcome == :blocked ? "" : text
  end

  # A categoria que o formulário de ticket sugere. A pessoa pode trocar antes de enviar.
  def ticket_category
    plain = I18n.transliterate(text).downcase
    INTENTS.each_key.find { |category| INTENTS[category].match?(plain) } || "question"
  end

  private

  attr_reader :user

  def answer
    reason = AssistantGuard.reason_for(text)
    return Result.new(outcome: :blocked, sources: [], guard_reason: reason) if reason

    sources = FaqRetriever.search(user.role, text)
    Result.new(outcome: sources.any? ? :answered : :no_match, sources: sources, guard_reason: nil)
  end

  # Para a observabilidade: só o perfil, o desfecho e contagens. Nunca o texto.
  def announce(found)
    ActiveSupport::Notifications.instrument("answer.assistant", role: user.role, outcome: found.outcome,
                                                                guard_reason: found.guard_reason,
                                                                sources: found.sources.size)
  end
end
