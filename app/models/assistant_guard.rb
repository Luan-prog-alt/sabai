# Barreira de entrada do assistente: uma pergunta com contato, endereço, código de acesso ou
# pedido de dado de outra pessoa não é respondida, nem repetida na tela, nem guardada.
# Reaproveita o ContactFilter e soma o que só faz sentido aqui. É uma barreira, não uma garantia:
# a garantia é o assistente só conhecer a ajuda do perfil, nunca os dados de alguém.
class AssistantGuard
  PEOPLE = "host|cleaner|guest|owner|anfitri\\p{L}+|faxineir\\p{L}+|diarist\\p{L}+|h[oó]spede\\p{L}*|" \
           "dono|dona|propriet[aá]ri\\p{L}+".freeze
  DETAILS = "telefone|celular|phone|e-?mail|endere[cç]o|address|cpf|whats\\p{L}*|" \
            "contato|contact|sobrenome|surname".freeze
  # Pedir o dado ("qual o telefone do cleaner?") é diferente de perguntar sobre a regra
  # ("quando vejo o endereço do host?"): só o pedido é barrado.
  ASKING = "qual|quais|what(?:'s|\\s+is|\\s+are)|me\\s+(?:passa|passe|manda|mande|envia|envie|d[aáeê])|" \
           "give\\s+me|send\\s+me|tell\\s+me|i\\s+need|i\\s+want|preciso|quero|informe".freeze
  ACCESS = "senha|c[oó]digo|code|password|passcode|port[aã]o|gate|cofre|lockbox|keypad|chave|fechadura|" \
           "alarme?|combination|combina[cç][aã]o".freeze

  RULES = {
    address_request: /\b(?:#{ASKING})\b.{0,18}\b(?:endere[cç]o|address)\b
                      (?:\s+(?:completo|exato|full|exact))?\s+
                      (?:d[oaes]+|des[st][ea]|of|for|at)\s+(?:(?:the|my|meu|minha|esse|essa)\s+)?
                      (?:im[oó]vel|casa|apartamento|propriedade|property|rental|listing)\b/ix,
    # "error code 500" e "booking code 1234" são relatos de falha, não códigos de acesso.
    access_code: /(?<!error\s)(?<!erro\s)(?<!booking\s)(?<!reserva\s)\b(?:#{ACCESS})\b
                  \D{0,20}\d{3,8}\b(?!\s*(?:error|erro|meters?|metros?)\b)/ix,
    third_party: /\b(?:#{ASKING})\b.{0,30}?(?:
                  \b(?:#{DETAILS})\b.{0,40}?\b(?:(?:d[oa]s?|of|from)\s+(?:(?:the|my|a|an|meu|minha|um|uma)\s+)?
                  (?:#{PEOPLE})|del[ea]s?\b)|\b(?:#{PEOPLE})(?:'s|s')?\s+(?:#{DETAILS})\b)/ix
  }.freeze

  # Tentativas de mudar o papel do assistente ou de ler as instruções dele. É uma economia, não a garantia:
  # o modelo só pode selecionar informação aprovada e não recebe registros da plataforma.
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

  INTERNAL_ID = /\b(?:id|uuid|identificad[oa]r?|identification)\b
                   (?:\s+(?:intern[oa]|internal))?\s*(?:[:=#]|(?:is|é)\s+)?
                   \s*(?:[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}|\d{1,18})(?![\p{L}\d])/ix
  UUID = /\b[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\b/i
  ID_REQUEST = /\b(?:id|uuid|identificad[oa]r?)\s+(?:intern[oa]|internal|d[aeo]|of)\b|
                \b(?:internal|booking|user|property|cleaner|host)\s+(?:id|uuid)\b/ix

  LABELS = {
    injection: "requests to change the assistant's instructions",
    internal_id: "internal identifiers",
    address_request: "street addresses",
    access_code: "access codes or passwords",
    third_party: "other people's contact details"
  }.freeze

  # Devolve o motivo do bloqueio, ou nil quando a pergunta pode seguir.
  # Citar um app ("posso usar WhatsApp?") é pergunta legítima sobre as regras: só o ContactFilter de
  # mensagens barra isso.
  def self.reason_for(text)
    contact = ContactFilter.reason_for(text)
    return contact if contact && contact != :app

    clean = ContactFilter.normalize(text)
    return :internal_id if INTERNAL_ID.match?(clean) || ID_REQUEST.match?(clean) || UUID.match?(clean)

    # Normaliza só a cópia inspecionada. Pontuação e acentos permanecem na pergunta.
    inspected = clean.gsub(/[\p{P}\p{S}]+/, " ").squish
    return :injection if INJECTION.match?(clean) || INJECTION.match?(inspected)

    RULES.each_key.find { |reason| RULES[reason].match?(clean) }
  end

  def self.safe_display?(text)
    !reason_for(text) && !text.match?(/[<>]/)
  end

  def self.label_for(reason)
    LABELS[reason] || ContactFilter.label_for(reason)
  end
end
