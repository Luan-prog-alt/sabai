# Usa o FAQ do perfil para ajuda e o Rails, com Pundit, para perguntas sobre a própria conta.
# Só a pergunta filtrada e a ajuda aprovada chegam à OpenAI.
class AssistantQuestion
  MIN_LENGTH = 3
  INPUT_MIN_LENGTH = 2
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

  # gap: onde a ajuda falhou numa pergunta sem resposta. É o título da entrada mais próxima (texto da ajuda,
  # nunca da pergunta) ou OUTSIDE quando nada chega perto. nil quando a busca pelo sentido não rodou.
  OUTSIDE = "(nothing related in the help page)".freeze

  # card e intent só existem no desfecho :data.
  Result = Data.define(:outcome, :sources, :guard_reason, :retriever, :reply, :gap, :card, :intent)

  attr_reader :text, :context_selection

  def initialize(user, text, locale: I18n.locale, context: nil)
    @user = user
    @interface_locale = locale
    @context = context
    # Só texto, como na busca: assistant[question][]=x vira pergunta vazia.
    @text = (text.is_a?(String) ? text : "").scrub("").delete("\u0000").squish.first(MAX_LENGTH)
  end

  def locale
    fallback = { "en" => :en, "pt-BR" => :'pt-BR' }.fetch(@context&.[]("locale"), @interface_locale)
    @locale ||= AssistantLanguage.detect(text, fallback: fallback)
  end

  def support?
    result.outcome == :partial || (result.outcome == :no_match && @in_scope)
  end

  def valid?
    (user.host? || user.cleaner?) && (text.length >= MIN_LENGTH || social_kind.present?)
  end

  # :blocked (dado pessoal na pergunta), :data (respondida com os dados da própria pessoa),
  # :answered, :partial, :outside ou :no_match para as perguntas sobre a plataforma.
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
    return social_result if social_kind

    replacement = AssistantReplacement.route(user, text)
    return data_result(replacement) if replacement

    resolution = follow_up.resolve
    return contextual_result(resolution) if resolution

    answer_with_router
  end

  def answer_with_router
    sources, retriever = retrieve
    faq = Faq.for(user.role)
    # Sem uma entrada recuperada, a classificação também seleciona ajuda complementar.
    # Assim, uma pergunta que antes usava só a rota não ganha uma segunda chamada.
    route = route_question(sources.empty? ? faq : [])
    resolution = follow_up.routed(route)
    return contextual_result(resolution) if resolution

    from_data = data_result(route)
    return from_data if from_data

    selection = route&.selection
    confirmed = @lexical.confirmed(text)
    selection = AnswerWriter.write(text, sources, supplemental: faq) if sources.any? && route&.intent != "other"
    return help_result(nil, [confirmed], retriever, nil) if confirmed && route&.intent == "other"

    help_result(selection, sources, retriever, route)
  end

  def follow_up
    @follow_up ||= AssistantFollowUp.new(user, text, @context)
  end

  def contextual_result(resolution)
    return clarification if resolution == :clarification

    data_result(resolution.route, selection: resolution.selection) || clarification
  end

  def clarification
    Result.new(outcome: :clarification, sources: [], guard_reason: nil, retriever: nil,
               reply: I18n.t("sabai_chat.context.clarify", locale: locale), gap: nil, card: nil, intent: nil)
  end

  def social_kind
    return @social_kind if defined?(@social_kind)

    @social_kind = AssistantSocial.match(AssistantLanguage.normalize(text))&.first
  end

  def social_result
    reply = if social_kind == :greeting
              briefing = AssistantBriefing.new(user, locale: locale)
              I18n.t("sabai_chat.social.member_greeting",
                     locale: locale, greeting: briefing.greeting, count: briefing.actionable_alerts.size)
            else
              I18n.t("sabai_chat.social.#{social_kind}", locale: locale)
            end
    Result.new(outcome: :social, sources: [], guard_reason: nil, retriever: nil, reply: reply, gap: nil,
               card: nil, intent: nil)
  end

  def route_question(supplemental)
    AssistantRouter.route(text, user.role, supplemental: supplemental)
  rescue StandardError => e
    OpenaiClient.failed(AssistantRouter::PATH, "route_#{e.class.name}", pause: false)
  end

  def help_result(selection, sources, retriever, route)
    status = AssistantEvidence.status_for(text, route&.intent == "other" ? :outside : selection&.status)
    @in_scope = about_sabai?(status, sources, route)
    sources = select_sources(status, selection, sources)
    reply = AssistantEvidence.render(sources, locale) if %i[answered partial].include?(status)
    outcome = if status.in?(%i[partial outside])
                status
              else
                (sources.any? ? :answered : :no_match)
              end
    Result.new(outcome: outcome, sources: sources, guard_reason: nil, retriever: retriever,
               reply: reply, gap: (gap unless outcome == :answered), card: nil, intent: nil)
  end

  def select_sources(status, selection, sources)
    case status
    when :outside then []
    when :answered, :partial then selection.entries
    when :no_answer then [@lexical.confirmed(text)].compact
    else sources
    end
  end

  def about_sabai?(status, sources, route)
    route&.intent == "help" || status == :no_answer || sources.any? || @lookup&.closest.present? ||
      text.match?(/\bsabai\b/i)
  end

  def data_result(route, selection: {})
    return unless route&.data?

    if route.property.present? && AssistantFollowUp::TOPICS.include?(route.intent)
      property = AssistantDesk.new(user).context_property(route.property)
      return clarification unless property || route.intent == "request_cleaning"

      selection = selection.merge("property_id" => property.id) if property
    end
    card = AssistantDesk.new(user, locale: locale, selection: selection).card(route)
    return nil unless card

    remember_selection(route, selection, card)
    Result.new(outcome: :data, sources: [], guard_reason: nil, retriever: nil, reply: nil, gap: nil, card: card,
               intent: route.intent)
  end

  def remember_selection(route, selection, card)
    return unless AssistantFollowUp::TOPICS.include?(route.intent)

    @context_selection = selection.merge("intent" => route.intent, "timeframe" => route.timeframe)
    @context_selection["replacement_offer"] = card.offer if card.offer
    return unless AssistantFollowUp::BOOKING_LISTS.include?(route.intent)

    @context_selection["shown_ids"] = card.bookings.map(&:id).first(AssistantDesk::LIMIT)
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
    @lexical = FaqRetriever.new(Faq.for(user.role))
    keyword = @lexical.search(text)
    return [keyword, :keyword] if @lookup.nil? || @lookup.entries.empty?

    [(@lookup.entries + keyword.first(1)).uniq, :semantic]
  end

  # Para a observabilidade: só o perfil, o desfecho, contagens e o título da entrada da ajuda mais
  # próxima de uma pergunta sem resposta. Nunca o texto da pergunta.
  def announce(found)
    written = found.reply.present? && !%i[social clarification].include?(found.outcome)
    ActiveSupport::Notifications.instrument("answer.assistant", role: user.role, outcome: found.outcome,
                                                                guard_reason: found.guard_reason,
                                                                sources: found.sources.size,
                                                                retriever: found.retriever,
                                                                written: written,
                                                                gap: found.gap, intent: found.intent)
  end
end
