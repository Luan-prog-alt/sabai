# Detecta o idioma da frase, sem contar nomes da interface como Find cleaners.
module AssistantLanguage
  PORTUGUESE = %w[achar acho agenda agendar ajuda anfitriao aqui as ate busca buscar chamado consigo como
                  contratar da das de diarista do dos e ela ele encontrar encontro essa esta eu existe fala faxina
                  foi funciona funcionalidade ganho hoje horario integra integracao integracoes limpar limpeza
                  limpezas mais meu minha muito na nas nao no nos o oferece onde os para pagamentos pelo permite
                  por possui posso pode preco profissionais qual quais quando quanto que quero recurso recursos
                  recebo reembolso suporta tem tenho uma vagas voce].to_set.freeze
  ENGLISH = %w[about am and are book can could do does feature features find for from get has have hire how i
               integrate integration is more my need on please see should support the their this to was what when
               where which who why will with you your].to_set.freeze
  PORTUGUESE_OPENERS = %w[como onde quando qual quais quanto].freeze
  ENGLISH_OPENERS = %w[can could do does how is what when where which who why will].freeze

  def self.detect(text, fallback: I18n.locale)
    clean = text.to_s.scrub.unicode_normalize(:nfc).downcase
    plain = normalize(clean)
    social = AssistantSocial.match(plain)
    return social.last || fallback if social

    words = plain.scan(/[a-z]+/)
    return :'pt-BR' if PORTUGUESE_OPENERS.include?(words.first)
    return :en if ENGLISH_OPENERS.include?(words.first)

    portuguese = words.count { |word| PORTUGUESE.include?(word) }
    english = words.count { |word| ENGLISH.include?(word) }
    portuguese += 1 if clean.match?(/[áàâãéêíóôõúç]/)
    return :'pt-BR' if portuguese.positive? && portuguese >= english

    english.positive? ? :en : fallback
  end

  def self.normalize(text)
    I18n.transliterate(text.to_s.scrub.unicode_normalize(:nfc).downcase, locale: :en, replacement: "�")
  end

  def self.interface_locale(preferred)
    language = preferred.to_s.split(",").first.to_s.split(";").first.to_s.strip
    I18n.locale == :'pt-BR' || language.match?(/\Apt(?:-|\z)/i) ? :'pt-BR' : :en
  end
end
