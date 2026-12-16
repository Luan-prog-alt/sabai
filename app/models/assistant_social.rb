# Match whole messages so a greeting cannot swallow an operational question.
module AssistantSocial
  PHRASES = {
    en: {
      greeting: ["hi", "hello", "hey", "hi there", "hello there", "good morning", "good afternoon", "good evening"],
      thanks: ["thanks", "thank you", "thanks a lot", "thanks so much", "thank you so much", "thanks for your help"],
      farewell: ["bye", "goodbye", "see you", "see you later", "take care", "good night"],
      check_in: ["how are you", "how are you doing", "hi how are you", "hello how are you"],
      acknowledgment: ["great", "got it", "sounds good"]
    },
    'pt-BR': {
      greeting: ["oi", "ola", "opa", "e ai", "bom dia", "boa tarde", "boa noite"],
      thanks: ["obrigado", "obrigada", "muito obrigado", "muito obrigada", "obrigado pela ajuda",
               "obrigada pela ajuda", "valeu", "agradeco"],
      farewell: ["tchau", "ate mais", "ate logo", "ate depois", "ate amanha", "ate a proxima"],
      check_in: ["tudo bem", "como vai", "como voce esta", "oi tudo bem", "ola tudo bem"],
      acknowledgment: ["beleza", "certo", "entendi", "combinado"]
    }
  }.freeze
  LOCALES = PHRASES.each_with_object({}) do |(locale, kinds), locales|
    kinds.values.flatten.each { |phrase| locales[phrase] = locale }
  end.freeze

  def self.match(normalized)
    single = match_phrase(normalized.gsub(/[!?.,]+/, " "))
    return single if single

    parts = normalized.split(/[!?.,;]+/).map(&:squish).reject(&:empty?)
    return if parts.size < 2

    matches = parts.map { |part| match_phrase(part) }
    return if matches.any?(&:nil?)

    locales = matches.filter_map(&:last).uniq
    kinds = matches.map(&:first)
    kind = kinds.include?(:thanks) && kinds.include?(:farewell) ? :thanks_farewell : kinds.last
    [kind, locales.one? ? locales.first : nil]
  end

  def self.match_phrase(phrase)
    phrase = phrase.squish.sub(/\s+sabai\z/, "")
    return [:acknowledgment, nil] if %w[ok okay].include?(phrase)

    PHRASES.each do |locale, kinds|
      kind = kinds.find { |_, phrases| phrases.include?(phrase) }&.first
      return [kind, locale] if kind
    end
    nil
  end
  private_class_method :match_phrase
end
