module AssistantScheduleGapRouting
  ENGLISH_MONTHS = Date::MONTHNAMES.drop(1).map(&:downcase).freeze
  PORTUGUESE_MONTHS = %w[janeiro fevereiro marco abril maio junho julho agosto
                         setembro outubro novembro dezembro].freeze
  ENGLISH_DATE = /(?<month>#{Regexp.union(ENGLISH_MONTHS)}) (?<day>\d{1,2})(?:st|nd|rd|th)?(?:,? (?<year>\d{4}))?/
  PORTUGUESE_DATE = /(?<day>\d{1,2}) de (?<month>#{Regexp.union(PORTUGUESE_MONTHS)})(?: de (?<year>\d{4}))?/
  SCHEDULE_DATE = /\b(?:\d{4}-\d{2}-\d{2}|#{ENGLISH_DATE}|#{PORTUGUESE_DATE})\b/
  GAP_QUESTION = /\A(?:(?:show\ me|list|what\ are|do\ i\ have|mostre|liste|quais(?:\ sao)?|tenho)\ )?
                  (?:(?:my\ |meus\ |minhas\ )?(?:schedule\ gaps|free\ (?:time|slots|hours)|open\ slots|
                  horarios\ (?:livres|disponiveis)|janelas\ livres)(?:\ eu\ tenho)?|
                  when\ am\ i\ free|am\ i\ free|quando\ estou\ livre|estou\ livre)\z/x
  OPPORTUNITY_QUESTION = /\A(?:(?:show\ me(?:\ on\ (?:a|the)\ map)?|list|find|what\ are|what|which|is\ there|
                          are\ there|do\ i\ have|mostre(?:-me)?(?:\ no\ mapa)?|liste|
                          quais(?:\ sao)?|que|tem|ha|existe|tenho)\ )?
                          (?:(?:my|any|some|available|compatible|cleaning|as|algum(?:as?)?)\ )*
                          (?:opportunities|jobs|vagas|oportunidades)(?:\ de\ limpeza)?
                          (?:\ (?:that\ )?(?:fit\ (?:the\ gaps\ in\ )?(?:my|the)[ ]
                          (?:schedule|calendar|availability|free\ time)|
                          compativeis|(?:que\ )?(?:cabem?|caibam?|se\ encaixam)\ (?:na\ minha\ agenda|
                          nos\ meus\ horarios(?:\ livres)?)))?
                          (?:\ (?:are\ available|can\ i\ take|eu\ tenho|posso\ pegar|estao\ disponiveis))?\z/x
  GEOGRAPHIC_TOPICS = %w[schedule_gaps schedule_opportunities].freeze

  private

  def schedule_question(phrase, periods)
    dates = phrase.to_enum(:scan, SCHEDULE_DATE).map { Regexp.last_match[0] }
    subject = phrase.gsub(SCHEDULE_DATE, "")
    periods.each_value { |pattern| subject = subject.sub(/\b#{pattern}\b/, "") }
    subject = subject.sub(/\b(?:upcoming|proximos?|proximas?)\b/, "")
    subject = subject.strip.sub(/(?:\A|\s+)(?:(?:on|for|in|em|no|na|para o)(?: dia)?|dia)\z/, "").squish
    intent = schedule_intent(subject, dates.any? || periods.any?)
    return unless intent
    return :clarification if dates.size + periods.size > 1

    date = schedule_date(dates.first) if dates.any?
    plan(intent, periods.first&.first || "upcoming", {}, date: date)
  rescue Date::Error
    :clarification
  end

  def schedule_intent(subject, has_period)
    return "schedule_gaps" if GAP_QUESTION.match?(subject)
    if OPPORTUNITY_QUESTION.match?(subject) && (has_period || subject.match?(/\b(?:opportunities|oportunidades|
      compatible|compativeis|fit|cabem?|caibam?|encaixam)\b/x))
      return "schedule_opportunities"
    end

    previous = @context&.fetch("intent", nil)
    previous if subject.empty? && has_period && GEOGRAPHIC_TOPICS.include?(previous)
  end

  def schedule_date(value)
    return Date.iso8601(value) unless value.include?(" ")

    name = ENGLISH_DATE.match(value) || PORTUGUESE_DATE.match(value)
    month = (ENGLISH_MONTHS.index(name[:month]) || PORTUGUESE_MONTHS.index(name[:month])) + 1
    today = ScheduleClock.today
    date = Date.new(name[:year]&.to_i || today.year, month, name[:day].to_i)
    name[:year].nil? && date < today ? date.next_year : date
  end
end
