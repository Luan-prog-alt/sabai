# Uma pergunta ao assistente, de turno único: nada é gravado.
# Dois caminhos. Pergunta sobre os dados da própria pessoa ("o que tenho amanhã?", "agende uma limpeza"):
# o AssistantRouter só diz a intenção e o AssistantDesk consulta o banco pelas policies e mostra a resposta,
# sem que dado da conta chegue ao LLM. Pergunta sobre como o Sabai funciona: segue pela ajuda, como abaixo.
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
  # Quanto a página espera pela rota além da busca da ajuda, que roda ao mesmo tempo.
  ROUTE_WAIT = 9

  # Na ordem de prioridade: "quero reclamar de um erro" é uma reclamação.
  INTENTS = {
    "complaint" => /reclam|complain|pessim|horrivel|absurd|inaceitavel|terrible|awful|unacceptable/,
    "failure" => /\b(?:erros?|errors?|bugs?|falha|failure|broken|crash\w*|trav\w+|quebr\w+)\b|
                  nao\s+(?:funciona|abre|carrega|consigo)|not\s+working|
                  (?:doesn'?t|does\s+not|won'?t)\s+(?:work|open|load)/x,
    "suggestion" => /sugest|suggest|seria\s+bom|poderia\s+ter|melhoria|ideia|\bidea\b|would\s+be\s+(?:nice|great)/
  }.freeze

  # gap: onde a ajuda falhou numa pergunta sem resposta. É o título da entrada mais próxima (texto da ajuda,
  # nunca da pergunta) ou OUTSIDE quando nada chega perto. nil quando a busca pelo sentido não rodou.
  OUTSIDE = "(nothing related in the help page)".freeze

  # card e intent só existem no desfecho :data.
  Result = Data.define(:outcome, :sources, :guard_reason, :retriever, :reply, :gap, :card, :intent)

  attr_reader :text

  def initialize(user, text)
    @user = user
    # Só texto, como na busca: assistant[question][]=x vira pergunta vazia.
    @text = (text.is_a?(String) ? text : "").scrub("").delete("\u0000").squish.first(MAX_LENGTH)
  end

  def valid?
    (user.host? || user.cleaner?) && text.length >= MIN_LENGTH
  end

  # :blocked (dado pessoal na pergunta), :data (respondida com os dados da própria pessoa),
  # :answered (achou na ajuda) ou :no_match (fora da ajuda).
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
    return blocked(reason) if reason

    # A rota só fala com a OpenAI, sem banco: roda enquanto a busca da ajuda acontece.
    routing = Thread.new { Rails.application.executor.wrap { AssistantRouter.route(text, user.role) } }
    routing.report_on_exception = false
    sources, retriever = retrieve
    from_data = data_result(route_from(routing))
    return from_data if from_data

    reply = AnswerWriter.write(text, sources)
    # O LLM leu as entradas e disse que elas não respondem: a busca trouxe vizinhas, não a resposta.
    # Ele só consegue tirar entradas da tela, nunca acrescentar.
    if reply == :no_answer
      sources = []
      reply = nil
    end
    Result.new(outcome: sources.any? ? :answered : :no_match, sources: sources, guard_reason: nil,
               retriever: retriever, reply: reply, gap: (gap if sources.empty?), card: nil, intent: nil)
  end

  # Sem rota (falha, demora ou erro na thread), a pergunta segue pela ajuda.
  def route_from(routing)
    routing.join(ROUTE_WAIT)&.value
  rescue StandardError
    nil
  end

  def data_result(route)
    card = route && AssistantDesk.new(user).card(route)
    return nil unless card

    Result.new(outcome: :data, sources: [], guard_reason: nil, retriever: nil, reply: nil, gap: nil, card: card,
               intent: route.intent)
  end

  def blocked(reason)
    Result.new(outcome: :blocked, sources: [], guard_reason: reason, retriever: nil, reply: nil, gap: nil,
               card: nil, intent: nil)
  end

  def gap
    @lookup && (@lookup.closest&.question || OUTSIDE)
  end

  # Pelo sentido, e junto a melhor entrada da busca por palavras: os vetores aproximam português e inglês,
  # mas não pegam toda flexão ("desmarco" não chega em cancelar), e as palavras pegam.
  # Se a busca pelo sentido não está disponível ou não achou nada, só por palavras.
  def retrieve
    @lookup = KnowledgeIndex.lookup(user.role, text)
    keyword = FaqRetriever.search(user.role, text)
    return [keyword, :keyword] if @lookup.nil? || @lookup.entries.empty?

    [(@lookup.entries + keyword.first(1)).uniq, :semantic]
  end

  # Para a observabilidade: só o perfil, o desfecho, contagens e o título da entrada da ajuda mais
  # próxima de uma pergunta sem resposta. Nunca o texto da pergunta.
  def announce(found)
    ActiveSupport::Notifications.instrument("answer.assistant", role: user.role, outcome: found.outcome,
                                                                guard_reason: found.guard_reason,
                                                                sources: found.sources.size,
                                                                retriever: found.retriever,
                                                                written: found.reply.present?,
                                                                gap: found.gap, intent: found.intent)
  end
end
