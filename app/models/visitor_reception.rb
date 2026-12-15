# A small local fast path. Broader questions still use PublicHelp and VisitorReply.
module VisitorReception
  Answer = Data.define(:reply, :audience, :signup)
  ROLE = /(?<role>hosts?|cleaners?|anfitri(?:ao|a)|diaristas?|faxineir[ao]s?)/
  SIGNUP = Regexp.union(
    /\A(?:(?:how[ ](?:(?:do|can)[ ]i|to)|can[ ]i|i[ ]want[ ]to|i'd[ ]like[ ]to)[ ])?
      (?:sign[ ]up|register|create[ ]an[ ]account)(?:[ ]as[ ](?:an?[ ])?#{ROLE})?\z/x,
    /\A(?:how (?:do|can) i|can i|i want to|i'd like to) (?:become|be|start as|work as) (?:an? )?#{ROLE}\z/,
    /\A(?:como[ ](?:eu[ ])?(?:faco[ ]para[ ]|posso[ ])?|quero[ ]|gostaria[ ]de[ ]|posso[ ])
      (?:me[ ]cadastr(?:ar|o)|me[ ]inscrev(?:er|o)|criar[ ]uma[ ]conta)(?:[ ]como[ ](?:um[ao]?[ ])?#{ROLE})?\z/x,
    /\A(?:como[ ](?:faco[ ]para[ ]|posso[ ])?|quero[ ]|gostaria[ ]de[ ]|posso[ ])
      (?:ser|virar|me[ ]tornar|trabalhar[ ]como)[ ](?:um[ao]?[ ])?#{ROLE}\z/x
  )

  TERMS = {
    host: /\A(?:(?:what is an?|what does|o que e(?: um[ao]?)?|o que significa) )?(?:host|anfitriao)(?: mean)?\z/,
    cleaner: /\A(?:(?:what is an?|what does|o que e(?: um[ao]?)?|o que significa) )?cleaner(?: mean)?\z/,
    turnover: /\A(?:(?:what is a|what does|o que e(?: um)?|o que significa) )?turnover(?: mean)?\z/,
    name: Regexp.union(
      /\A(?:what does (?:the name )?sabai mean|what is the meaning of sabai)\z/,
      /\A(?:o que significa (?:o nome )?sabai|qual o significado de sabai)\z/
    )
  }.freeze

  GUIDES = {
    "What is Sabai?" => Regexp.union(
      /\A(?:what is sabai|how does sabai work|what does sabai do)\z/,
      /\A(?:o que e (?:o )?sabai|como (?:o )?sabai funciona|como funciona (?:o )?sabai|para que serve (?:o )?sabai)\z/
    ),
    "How does Sabai work for hosts?" => Regexp.union(
      /\A(?:how does sabai work for hosts?|como (?:o )?sabai funciona para hosts?)\z/,
      /\A(?:how[ ](?:do|can)[ ]i[ ](?:find|hire)|i[ ](?:need|want)|i(?:'m|[ ]am)[ ]looking[ ]for)[ ]
        (?:a[ ]|more[ ])?(?:cleaners?|cleaning[ ]professionals?)(?:[ ]for[ ]my[ ]rental)?\z/x,
      /\A(?:como[ ](?:posso[ ])?(?:encontrar|contratar)|preciso[ ]de|quero[ ]encontrar)[ ]
        (?:um[ao]?[ ])?(?:cleaners?|faxineir[ao]s?|profissionais[ ]de[ ]limpeza)\z/x
    ),
    "How does Sabai work for cleaners?" => Regexp.union(
      /\A(?:how does sabai work for cleaners?|como (?:o )?sabai funciona para cleaners?)\z/,
      /\A(?:how[ ](?:do|can)[ ]i[ ]find|i[ ](?:want|need)(?:[ ]to[ ]find)?|i(?:'m|[ ]am)[ ]looking[ ]for)[ ]
        cleaning[ ](?:jobs|opportunities|work)(?:[ ]near[ ]me)?\z/x,
      /\A(?:como[ ](?:posso[ ])?encontrar|quero[ ]encontrar|procuro|busco)[ ]
        (?:vagas|trabalho|oportunidades)[ ]de[ ](?:limpeza|faxina)\z/x
    )
  }.freeze

  def self.answer(text, locale:)
    phrase = AssistantLanguage.normalize(text).sub(/[.!?]+\z/, "").sub(/ (?:on|no) sabai\z/, "")
    signup = SIGNUP.match(phrase)
    return registration(signup[:role], locale) if signup

    term = TERMS.find { |_, pattern| pattern.match?(phrase) }&.first
    return Answer.new(I18n.t("sabai_chat.reception.#{term}", locale: locale), nil, false) if term

    title = GUIDES.find { |_, pattern| pattern.match?(phrase) }&.first
    entry = PublicHelp.entries.find { |item| item.question == title } if title
    Answer.new(entry.answer_for(locale), entry.audience, false) if entry
  end

  def self.registration(role, locale)
    audience = case role
               when /\A(?:host|anfitri)/ then "host"
               when String then "cleaner"
               end
    reply = I18n.t("sabai_chat.invite_#{audience || 'both'}", locale: locale)
    Answer.new(reply, audience, true)
  end
  private_class_method :registration
end
