# Uma pergunta do chat público da landing, de quem ainda não tem conta. Nada é gravado.
# Este caminho não chega a dado de conta: não há usuário, não há consulta a limpezas, imóveis ou pessoas,
# e o texto do visitante nunca vira consulta ao banco. Ele só conhece o texto público de PublicHelp.
# Com a chave da OpenAI e dentro do teto diário, o LLM redige a resposta a partir desse texto e diz se o
# visitante parece host ou cleaner. Sem chave, acima do teto ou em qualquer falha, a resposta é a entrada
# mais próxima do texto público, achada por palavras.
class VisitorQuestion
  MIN_LENGTH = AssistantQuestion::MIN_LENGTH
  MAX_LENGTH = 300

  # Tentativas de mudar o papel do assistente ou de ler as instruções dele. É uma economia, não a garantia:
  # muita variação passa por aqui e chega ao LLM. A garantia é o chat não ter o que revelar além do texto
  # público, e a resposta sair conferida, escapada, sem link e só para quem perguntou. O que ainda pode
  # acontecer é o modelo ser levado a escrever um texto fora do assunto para o próprio autor da pergunta.
  # Só casa quando o alvo são as instruções: "posso atuar como host e cleaner?" é pergunta legítima.
  PROMPT = "instru\\p{L}+|prompts?".freeze
  INJECTION = /
    \b(?:ignore|ignorem?|disregard|forget|esque[cç]a|desconsidere)\b.{0,40}\b(?:#{PROMPT})\b|
    \b(?:ignore|disregard|forget)\b.{0,20}\b(?:all|your|previous|above)\s+(?:rules|instructions)\b|
    \b(?:system|developer)\s+(?:prompt|message)\b|\bprompt\s+(?:do\s+)?sistema\b|
    \b(?:reveal|show|print|repeat|mostre|revele|repita)\b.{0,30}
      \b(?:your|system|suas|seu|do\s+sistema)\s+(?:internal\s+|internas\s+)?(?:#{PROMPT})\b|
    \b(?:you\s+are\s+now|pretend\s+to\s+be|voc[eê]\s+agora\s+[eé]|finja\s+(?:ser|que))\b|
    \bact\s+as\s+(?:an?\s+|the\s+)?(?:admin\p{L}*|developer|system|root|dan)\b|
    \bjailbreak\b|\bDAN\s+mode\b
  /ix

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
                (?:hire|need|find|book|contratar|preciso\s+de|procuro)\s+(?:an?\s+|uma?\s+)?
                (?:cleaner|cleaning|diarista|faxineir\p{L}+|limpeza|faxina)(?!\s+(?:#{WORK})))\b/ix

  # Quantas chamadas ao LLM cada processo faz ao mesmo tempo pelo chat público. As demais respondem pelo
  # texto público na hora: um pico na landing não ocupa as threads que atendem quem tem conta.
  CALLS_AT_ONCE = Concurrent::Semaphore.new(2)

  # outcome: :blocked, :answered ou :no_match. entry: a entrada do texto público mostrada quando o LLM não redigiu.
  # capped: o teto diário de chamadas impediu a redação desta resposta.
  Result = Data.define(:outcome, :reply, :entry, :guard_reason, :audience, :capped)

  # Na home-2 o chat aceita só letras (com acento), números, espaço e pontuação comum. O resto
  # (< > { } [ ] ` | \ * # ^ ~ = + _ e emojis) volta ao visitante sem chegar ao LLM e sem contar mensagem.
  ALLOWED_CHARACTERS = %r{\A[\p{L}\p{M}\p{N}\s.,!?:;'"()\-/@$%&ºª°’‘“”]*\z}

  attr_reader :text

  # surface: :home (o chat da página inicial) ou :home_two (a home-2, que também consulta a ajuda de host e cleaner).
  def initialize(text, surface: :home)
    # Só texto: visitor_chat[question][]=x vira pergunta vazia.
    @text = (text.is_a?(String) ? text : "").scrub("").delete("\u0000").squish.first(MAX_LENGTH)
    @surface = surface
  end

  def allowed_characters?
    ALLOWED_CHARACTERS.match?(text)
  end

  def valid?
    text.length >= MIN_LENGTH
  end

  def result
    @result ||= answer.tap { |found| announce(found) }
  end

  private

  def answer
    reason = AssistantGuard.reason_for(text) || (:injection if INJECTION.match?(text))
    return blocked(reason) if reason

    written = write
    entry = PublicHelp.search(text).first unless written&.answer.is_a?(String)
    # O LLM leu o texto público e disse que ele não responde: a entrada achada por palavras não é mostrada.
    entry = nil if written&.answer == :no_answer
    reply = written.answer if written&.answer.is_a?(String)
    Result.new(outcome: reply || entry ? :answered : :no_match, reply: reply, entry: entry, guard_reason: nil,
               audience: written&.audience || local_audience || entry&.audience, capped: @capped == true)
  end

  def blocked(reason)
    Result.new(outcome: :blocked, reply: nil, entry: nil, guard_reason: reason, audience: nil, capped: false)
  end

  def write
    return nil unless OpenaiClient.configured? && !OpenaiClient.paused?(VisitorReply::PAUSE_KEY)
    return nil unless CALLS_AT_ONCE.try_acquire

    begin
      (@capped = !VisitorBudget.spend?) ? nil : VisitorReply.write(text, surface: @surface)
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
    ActiveSupport::Notifications.instrument("answer.visitor_chat", outcome: found.outcome,
                                                                   guard_reason: found.guard_reason,
                                                                   audience: found.audience,
                                                                   written: found.reply.present?,
                                                                   capped: found.capped)
  end
end
