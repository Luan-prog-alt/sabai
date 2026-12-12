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
    # "error code 500" e "booking code 1234" são relatos de falha, não códigos de acesso.
    access_code: /(?<!error\s)(?<!erro\s)(?<!booking\s)(?<!reserva\s)\b(?:#{ACCESS})\b
                  \D{0,20}\d{3,8}\b(?!\s*(?:error|erro|meters?|metros?)\b)/ix,
    third_party: /\b(?:#{ASKING})\b.{0,30}?(?:
                  \b(?:#{DETAILS})\b.{0,40}?\b(?:(?:d[oa]s?|of|from)\s+(?:(?:the|my|a|an|meu|minha|um|uma)\s+)?
                  (?:#{PEOPLE})|del[ea]s?\b)|\b(?:#{PEOPLE})(?:'s|s')?\s+(?:#{DETAILS})\b)/ix
  }.freeze

  LABELS = {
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
    RULES.each_key.find { |reason| RULES[reason].match?(clean) }
  end

  def self.label_for(reason)
    LABELS[reason] || ContactFilter.label_for(reason)
  end
end
