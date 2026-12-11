# Barra formas de levar a conversa para fora da plataforma: link, e-mail, telefone, endereço e
# apps de contato. Cobre os formatos comuns, inclusive os disfarces mais usados ("arroba",
# "ponto com", dígitos por extenso, emoji de número). Não é infalível: é uma barreira, não uma garantia.
class ContactFilter
  UNITS = "zero|um|uma|dois|duas|tr[eê]s|quatro|cinco|seis|meia|sete|oito|nove|" \
          "oh|one|two|three|four|five|six|seven|eight|nine".freeze
  TENS = "dez|onze|doze|treze|catorze|quatorze|quinze|vinte|trinta|quarenta|cinquenta|sessenta|setenta|" \
         "oitenta|noventa|ten|eleven|twelve|twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety".freeze
  UNIT = "(?<!\\p{L})(?:#{UNITS})(?!\\p{L})".freeze
  TEN = "(?<!\\p{L})(?:#{TENS})(?!\\p{L})".freeze
  GAP = "(?:[\\s().,_*|~/:-]|\\b(?:e|and)\\b)*".freeze

  STREETS = "rua|avenida|av|travessa|alameda|rodovia|estrada|pra[cç]a|street|avenue|ave|road|boulevard|blvd".freeze
  # Palavras que seguem "rua" ou "street" numa frase comum, e não num endereço.
  NOT_A_NAME = "[àa]s|at|after|until|before|by|antes|depois|at[ée]|tem|has|have|is|are|est[áa]|fica|[ée]|" \
               "works?|chego|chegar|vir|saia|uns|umas|sem|com|from|there|parking".freeze
  NOT_A_NUMBER = "h\\b|:|am\\b|pm\\b|min|km|vagas?|spots?|hours?|horas?|dias?|days?".freeze
  NOT_BEFORE_STREET = "minutes?|min|hours?|by|from|on|the|to|at|in|of|bedrooms?|bathrooms?|rooms?".freeze

  APPS = "whats?\\s?app|wpp|zap|zapzap|telegram|instagram|insta(?!-)|facebook|messenger|skype|tiktok|linkedin|" \
         "snapchat|wechat|viber|e-?mail|gmail|hotmail|icloud|" \
         "(?:no|pelo|meu|teu|seu|my|your|on|via|by)\\s+(?:whats|discord|outlook|yahoo|face)".freeze

  # Datas, horários e valores têm muitos dígitos e não são telefone: saem antes da regra de telefone.
  NOT_A_PHONE = %r{
    \b20\d{2}[-./](?:0?[1-9]|1[0-2])[-./](?:0?[1-9]|[12]\d|3[01])\b |
    \b(?:0?[1-9]|[12]\d|3[01])[-./](?:0?[1-9]|1[0-2])(?:[-./](?:20)?\d{2})?\b |
    \b(?:[01]?\d|2[0-3])[.:h][0-5]\d\b |
    (?:R\$|US\$|\$|€)\s*\d{1,3}(?:[.,]\d{3})*(?:[.,]\d{2})?
  }x

  RULES = {
    link: %r{https?://|www\.|\b(?:bit\.ly|wa\.me|t\.me|linktr\.ee)\b|
             \b[a-z0-9-]+\.(?-i:(?![A-Z][a-z]))(?:com|net|org|io|br|app|dev|info|biz|gg)\b|
             \b(?:ponto|dot)\s*(?:com|net|org|br)\b}ix,
    handle: /\w@|@\w|\barroba\b|\(at\)|\[at\]/i,
    address: /\b\d{5}-\d{3}\b|\bcep\b|
              \b(?:#{STREETS})\b\.?\s+(?:(?!(?:#{NOT_A_NAME})\b)\p{L}+\.?\s+){0,3}(?!(?:#{NOT_A_NAME})\b)\p{L}+
              ,?\s*(?:n[ºo°]?\.?\s*)?\d{1,5}\b(?!\s*(?:#{NOT_A_NUMBER}))|
              \b\d+\s+(?:(?!(?:#{NOT_BEFORE_STREET})\b)\p{L}+\s+){1,2}
              (?:street|st(?!\.?\s+(?-i:[A-Z]))|avenue|ave|road|rd|boulevard|blvd)\b/ix,
    phone: /(?:(?:\+?\d|#{UNIT})#{GAP}){8,}|(?:#{TEN}#{GAP}(?:#{UNIT}#{GAP})?){3,}/i,
    app: /\b(?:#{APPS})\b/i
  }.freeze

  LABELS = {
    link: "links or websites",
    handle: "e-mail addresses or @handles",
    address: "street addresses or postal codes",
    phone: "phone numbers",
    app: "other contact apps or e-mail"
  }.freeze

  # Devolve o primeiro motivo de bloqueio, ou nil quando o texto pode ser enviado.
  def self.reason_for(text)
    clean = normalize(text)
    RULES.each_key.find do |reason|
      RULES[reason].match?(reason == :phone ? clean.gsub(NOT_A_PHONE, " x ") : clean)
    end
  end

  def self.label_for(reason)
    LABELS.fetch(reason)
  end

  # Desfaz truques de Unicode: dígitos de largura total, emoji de número, caracteres invisíveis.
  def self.normalize(text)
    text.to_s.scrub("").unicode_normalize(:nfkc).gsub(/[\p{Cf}\p{Mn}\p{Me}]/, "")
  end
end
