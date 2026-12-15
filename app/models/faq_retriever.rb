# Acha, na ajuda do perfil, as entradas mais próximas de uma pergunta em português ou inglês.
# Lê só Faq.for(role): cada perfil recupera a própria ajuda, e nenhum dado de usuário entra aqui.
# Sem banco e sem serviço externo: o texto é pequeno e muda por PR.
class FaqRetriever
  LIMIT = 3
  # Uma palavra solta que só aparece numa resposta não basta, a não ser que seja a pergunta inteira.
  MIN_SCORE = 3.0
  MIN_SCORE_WHEN_ALL_MATCH = 1.5
  QUESTION_WEIGHT = 2

  STOPWORDS = %w[
    the and for are was how what when where who why can could should would will does did has have had with from
    that this they them their you your not but any all get into each its also then there about want need know
    make much many write more
    como que qual quais quando onde quem para por com sem uma uns umas meu minha meus minhas seu sua seus suas
    voce ele ela isso esse essa este esta nao sim faco fazer posso pode quero queria saber gostaria preciso
    tem ter ser sobre mais muito eu quanto abro abrir tenho vejo ver marco marcar recebo sabai
  ].to_set.freeze

  # Palavra inteira => termo. Para palavras curtas, em que um prefixo pegaria palavras sem relação.
  WORDS = {
    "pay" => %w[pay pays paid pagar pago pague pagam money dinheiro],
    "message" => %w[chat talk falo falar fale],
    "choose" => %w[pick],
    "find" => %w[find finds finding acho achar encontro encontrar procuro procurar],
    "host" => %w[host hosts anfitriao anfitrioes anfitria anfitrias],
    "card" => %w[card cards cartao cartoes],
    "work" => %w[work works funciona funcionam],
    "cleaner" => %w[cleaner cleaners diarista diaristas faxineira faxineiras faxineiro faxineiros],
    "help" => %w[help ajuda support suporte],
    "job" => %w[job jobs vaga vagas emprego],
    "hour" => %w[hora horas hour hours],
    "time" => %w[time times horario horarios],
    "price" => %w[price prices preco precos valor valores cost costs custa custo],
    "access" => %w[access acesso acessos code codes codigo codigos],
    "apply" => %w[apply applied application applications],
    "start" => %w[start starts started starting],
    "finish" => %w[termino terminar terminei termina],
    "task" => %w[task tasks],
    "ticket" => %w[ticket tickets chamado chamados],
    "request" => %w[pedido pedidos book agendar contratar],
    "review" => %w[nota notas rate rating ratings],
    "fee" => %w[fee fees taxa taxas],
    "suggestion" => %w[suggestion suggestions],
    "follow" => %w[follow]
  }.flat_map { |term, words| words.map { |word| [word, term] } }.to_h.freeze

  # Prefixo => termo. Só radicais longos, que aproximam português e inglês e as flexões da palavra.
  CANON = {
    "payout" => "payout", "repasse" => "payout", "pagament" => "pay",
    "cancel" => "cancel", "desmarc" => "cancel",
    "endereco" => "address", "address" => "address",
    "avali" => "review", "review" => "review",
    "mensag" => "message", "messag" => "message", "convers" => "message",
    "limp" => "clean", "faxin" => "clean", "clean" => "clean",
    "dispon" => "availability", "availab" => "availability",
    "perfil" => "profile", "profil" => "profile",
    "candidat" => "apply",
    "reclam" => "complaint", "complain" => "complaint", "sugest" => "suggestion",
    "defin" => "set", "configur" => "set", "ajust" => "set",
    "comec" => "start", "inici" => "start",
    "finaliz" => "finish", "conclu" => "finish", "finish" => "finish", "complet" => "finish",
    "taref" => "task",
    "solicit" => "request", "request" => "request",
    "escolh" => "choose", "choos" => "choose",
    "acompanh" => "follow",
    "aceit" => "accept", "accept" => "accept", "recus" => "decline", "declin" => "decline"
  }.freeze

  def self.search(role, query, limit: LIMIT)
    new(Faq.for(role)).search(query, limit: limit)
  end

  def initialize(entries)
    @entries = entries
    @docs = entries.map { |entry| [entry, forms(entry).map { |form| terms(form).to_set }, terms(entry.answer).to_set] }
  end

  # As entradas em ordem de proximidade. Vazio quando nada chega perto: o assunto não é da ajuda.
  def search(query, limit: LIMIT)
    wanted = terms(query).uniq
    scored = @docs.filter_map do |entry, in_questions, in_answer|
      score = in_questions.filter_map do |in_question|
        weights = wanted.map { |term| weight(term, in_question, in_answer) }
        weights.sum if weights.sum >= (weights.all?(&:positive?) ? MIN_SCORE_WHEN_ALL_MATCH : MIN_SCORE)
      end.max
      [entry, score] if score
    end
    ranked = scored.sort_by.with_index { |(_, score), index| [-score, index] }.map(&:first)
    ([confirmed(query)] + ranked).compact.uniq.first(limit)
  end

  # Em caso de recusa do modelo, só uma variante com os mesmos termos sustenta o fallback.
  def confirmed(query)
    wanted = terms(query).uniq.sort
    return if wanted.empty?

    @entries.find do |entry|
      forms(entry).any? { |variant| terms(variant).uniq.sort == wanted }
    end
  end

  private

  def forms(entry)
    [entry.question, *entry.also_asked.flat_map { |variant| variant.split(/[?!]/) }]
  end

  def weight(term, in_question, in_answer)
    return rarity(term) * QUESTION_WEIGHT if in_question.include?(term)

    in_answer.include?(term) ? rarity(term) : 0
  end

  # Termo que aparece em poucas entradas diz mais do que um que aparece em todas.
  def rarity(term)
    @rarity ||= {}
    @rarity[term] ||= begin
      found = @docs.count do |_, questions, answer|
        questions.any? do |terms|
          terms.include?(term)
        end || answer.include?(term)
      end
      Math.log(1 + (@docs.size.to_f / found))
    end
  end

  def terms(text)
    I18n.transliterate(text.to_s.scrub("")).downcase.scan(/[a-z]+/).filter_map do |word|
      canon(word) unless word.length < 3 || STOPWORDS.include?(word)
    end
  end

  def canon(word)
    return WORDS.fetch(word) if WORDS.key?(word)

    prefix = CANON.each_key.find { |candidate| word.start_with?(candidate) }
    return CANON.fetch(prefix) if prefix

    # O mesmo radical para o singular e para as flexões: code/codes, time/times, close/closed.
    word.length > 3 ? word.sub(/(?:ing|ed|es|e|s)\z/, "") : word
  end
end
