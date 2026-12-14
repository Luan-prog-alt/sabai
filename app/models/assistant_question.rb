# Uma pergunta ao assistente de ajuda, de turno único: nada é gravado.
# O assistente só conhece a ajuda do perfil de quem pergunta. Dado de usuário, de booking,
# de mensagem ou de ticket nunca entra aqui, então não há o que vazar de outra pessoa.
# Com a chave da OpenAI configurada, o texto da pergunta (e só ele, depois do AssistantGuard) é enviado
# para virar vetor, a busca é pelo sentido (KnowledgeIndex) e o LLM redige uma resposta curta a partir
# das entradas achadas (AnswerWriter). Sem chave ou em qualquer falha, nada sai da aplicação: a busca é
# por palavras (FaqRetriever) e a página mostra só as entradas da ajuda.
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

  Result = Data.define(:outcome, :sources, :guard_reason, :retriever, :reply)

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
    return Result.new(outcome: :blocked, sources: [], guard_reason: reason, retriever: nil, reply: nil) if reason

    sources, retriever = retrieve
    reply = AnswerWriter.write(text, sources)
    # O LLM leu as entradas e disse que elas não respondem: a busca trouxe vizinhas, não a resposta.
    # Ele só consegue tirar entradas da tela, nunca acrescentar.
    if reply == :no_answer
      sources = []
      reply = nil
    end
    Result.new(outcome: sources.any? ? :answered : :no_match, sources: sources, guard_reason: nil,
               retriever: retriever, reply: reply)
  end

  # Primeiro pelo sentido. Se a busca semântica não está disponível ou não achou nada, por palavras.
  def retrieve
    semantic = KnowledgeIndex.search(user.role, text)
    return [semantic, :semantic] if semantic.present?

    [FaqRetriever.search(user.role, text), :keyword]
  end

  # Para a observabilidade: só o perfil, o desfecho e contagens. Nunca o texto.
  def announce(found)
    ActiveSupport::Notifications.instrument("answer.assistant", role: user.role, outcome: found.outcome,
                                                                guard_reason: found.guard_reason,
                                                                sources: found.sources.size,
                                                                retriever: found.retriever,
                                                                written: found.reply.present?)
  end
end
