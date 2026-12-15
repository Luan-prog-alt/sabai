# Uma pergunta do chat público da landing, de quem ainda não tem conta. Nada é gravado.
# Este caminho não chega a dado de conta: não há usuário, não há consulta a limpezas, imóveis ou pessoas,
# e o texto do visitante nunca vira consulta ao banco. Ele só conhece o texto público de PublicHelp.
# Dentro do teto diário, o LLM seleciona trechos revisados e sugere o perfil do visitante. A home-2
# inclui também a ajuda de host e cleaner. Sem a OpenAI, a busca por palavras usa o HELP público.
class VisitorQuestion
  MIN_LENGTH = AssistantQuestion::MIN_LENGTH
  MAX_LENGTH = 300

  # Sinais locais do perfil, para quando o LLM não respondeu. "Preciso de uma faxineira" é um host;
  # "preciso de trabalho de faxina" é um cleaner.
  WORK = "work|jobs?|gigs?|trabalhos?|vagas?".freeze
  CLEANER_SIGNS = /\b(?:trabalhar|work(?:ing)?\s+as|procuro\s+(?:vagas?|trabalho)|ganh\p{L}+|earn\p{L}*|payout|
                   (?:find|need|want|get|looking\s+for)\s+(?:a\s+)?(?:cleaning\s+)?(?:#{WORK})|
                   (?:trabalho|vagas?)\s+de\s+(?:limpeza|faxina|diarista)|
                   (?:sou|i\s+am|i'm)\s+(?:uma?\s+|a\s+)?(?:diarista|faxineir\p{L}+|cleaner)|become\s+a\s+cleaner|
                   as\s+a\s+cleaner|como\s+(?:diarista|faxineir\p{L}+))\b/ix
  HOST_SIGNS = /\b(?:my\s+(?:property|rental|apartment|house|listing)|meu\s+(?:im[oó]vel|apartamento|apto)|
                minha\s+(?:casa|propriedade)|airbnb|guests?|h[oó]spedes?|anfitri\p{L}+|as\s+a\s+host|
                (?:hire|need|find|book|achar|acho|encontrar|contratar|preciso\s+de|procuro)\s+
                (?:(?:an?|uma?|mais|more)\s+)?
                (?:cleaners?|cleaning|diarista|faxineir\p{L}+|limpeza|faxina)(?!\s+(?:#{WORK})))\b/ix

  # Quantas chamadas ao LLM cada processo faz ao mesmo tempo pelo chat público. As demais respondem pelo
  # texto público na hora: um pico na landing não ocupa as threads que atendem quem tem conta.
  CALLS_AT_ONCE = Concurrent::Semaphore.new(2)

  # outcome: :blocked, :answered ou :no_match. entry: a entrada do texto público mostrada quando o LLM não redigiu.
  # capped: o teto diário de chamadas impediu a redação desta resposta.
  Result = Data.define(:outcome, :reply, :entry, :guard_reason, :audience, :capped, :partial, :signup) do
    def initialize(signup: false, **fields)
      super
    end
  end

  # Na home-2 o chat aceita só letras (com acento), números, espaço e pontuação comum. O resto
  # (< > { } [ ] ` | \ * # ^ ~ = + _ e emojis) volta ao visitante sem chegar ao LLM e sem contar mensagem.
  ALLOWED_CHARACTERS = %r{\A[\p{L}\p{M}\p{N}\s.,!?:;'"()\-/@$%&ºª°’‘“”]*\z}

  attr_reader :text

  # surface: :home (o chat da página inicial) ou :home_two (a home-2, que também consulta a ajuda de host e cleaner).
  def initialize(text, surface: :home, locale: I18n.locale)
    # Só texto: visitor_chat[question][]=x vira pergunta vazia.
    @text = (text.is_a?(String) ? text : "").scrub("").delete("\u0000").squish.first(MAX_LENGTH)
    @surface = surface
    @interface_locale = locale
  end

  def allowed_characters?
    ALLOWED_CHARACTERS.match?(text)
  end

  def locale
    @locale ||= AssistantLanguage.detect(text, fallback: @interface_locale)
  end

  def valid?
    text.length >= MIN_LENGTH || social_kind.present?
  end

  def result
    @result ||= answer.tap { |found| announce(found) }
  end

  private

  def answer
    local = local_result
    return local if local

    candidates = PublicHelp.search(text, limit: FaqRetriever::LIMIT)
    written = write(candidates)
    selection = written&.selection
    status = AssistantEvidence.status_for(text, selection&.status)
    reply = AssistantEvidence.render(selection.entries, locale) if selection&.entries&.any?
    entry = if selection.nil?
              candidates.first
            elsif status == :no_answer
              PublicHelp.confirmed(text)
            end
    outcome = reply || entry ? :answered : status || :no_match
    Result.new(outcome: outcome, reply: reply, entry: entry, guard_reason: nil,
               audience: written&.audience || local_audience || entry&.audience,
               capped: @capped == true, partial: status == :partial)
  end

  def local_result
    reason = AssistantGuard.reason_for(text)
    return blocked(reason) if reason

    return social_result if social_kind
    return unless @surface == :home

    @reception = VisitorReception.answer(text, locale: locale)
    return unless @reception

    Result.new(outcome: :answered, reply: @reception.reply, entry: nil, guard_reason: nil,
               audience: @reception.audience, capped: false, partial: false, signup: @reception.signup)
  end

  def social_kind
    return @social_kind if defined?(@social_kind)

    @social_kind = AssistantSocial.match(AssistantLanguage.normalize(text))&.first
  end

  def social_result
    reply = I18n.t("sabai_chat.social.#{social_kind}", locale: locale)
    Result.new(outcome: :social, reply: reply, entry: nil, guard_reason: nil,
               audience: nil, capped: false, partial: false)
  end

  def blocked(reason)
    Result.new(outcome: :blocked, reply: nil, entry: nil, guard_reason: reason, audience: nil, capped: false,
               partial: false)
  end

  def write(candidates)
    return nil unless OpenaiClient.configured? && !OpenaiClient.paused?(VisitorReply::PAUSE_KEY)
    return nil unless CALLS_AT_ONCE.try_acquire

    begin
      (@capped = !VisitorBudget.spend?) ? nil : VisitorReply.write(text, primary: candidates, surface: @surface)
    ensure
      CALLS_AT_ONCE.release
    end
  end

  def local_audience
    cleaner = CLEANER_SIGNS.match?(text)
    host = HOST_SIGNS.match?(text)
    return nil if cleaner == host

    cleaner ? "cleaner" : "host"
  end

  # Para a observabilidade: o desfecho, o perfil sugerido e se o LLM redigiu. Nunca o texto da pergunta.
  def announce(found)
    written = found.reply.present? && found.outcome != :social && !@reception
    ActiveSupport::Notifications.instrument("answer.visitor_chat", outcome: found.outcome,
                                                                   guard_reason: found.guard_reason,
                                                                   audience: found.audience,
                                                                   written: written,
                                                                   capped: found.capped)
  end
end
