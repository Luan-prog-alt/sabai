module AssistantScheduleGapRouting
  ENGLISH_MONTHS = Date::MONTHNAMES.drop(1).map(&:downcase).freeze
  PORTUGUESE_MONTHS = %w[janeiro fevereiro marco abril maio junho julho agosto
                         setembro outubro novembro dezembro].freeze
  ENGLISH_DATE = /(?<month>#{Regexp.union(ENGLISH_MONTHS)}) (?<day>\d{1,2})(?:st|nd|rd|th)?(?:,? (?<year>\d{4}))?/
  PORTUGUESE_DATE = /(?<day>\d{1,2}) de (?<month>#{Regexp.union(PORTUGUESE_MONTHS)})(?: de (?<year>\d{4}))?/
  DAY_OF_MONTH = /(?:(?:dia|the) \d{1,2}(?:st|nd|rd|th)?|\d{1,2}(?:st|nd|rd|th))/
  ENGLISH_WEEKDAYS = Date::DAYNAMES.map(&:downcase).freeze
  PORTUGUESE_WEEKDAYS = %w[domingo segunda terca quarta quinta sexta sabado].freeze
  WEEKDAY = /#{Regexp.union(ENGLISH_WEEKDAYS + PORTUGUESE_WEEKDAYS)}(?:-feira)?/
  SCHEDULE_DATE = /\b(?:\d{4}-\d{2}-\d{2}|#{ENGLISH_DATE}|(?:dia )?#{PORTUGUESE_DATE}|#{DAY_OF_MONTH}|#{WEEKDAY})\b/
  DAY_QUESTION = /\A(?:(?:(?:how|what)\ (?:is|was|does)|what(?:'s|\ is)\ on|show\ me|
                  como\ (?:esta|vai\ estar)|qual\ e|mostre)\ )?
                  (?:my\ (?:cleaning\ )?schedule(?:\ look\ like)?|(?:a\ )?minha\ agenda(?:\ de\ limpezas)?)\z/x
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
    subject = subject.strip.sub(/(?:\A|\s+)(?:(?:on|for|in|em|no|na|de|para(?: [oa])?)(?: dia)?|dia)\z/, "").squish
    daily = dates.any? || periods.key?("today") || periods.key?("tomorrow")
    intent = schedule_intent(subject, dates.any? || periods.any?)
    intent ||= "schedule_day" if daily && DAY_QUESTION.match?(subject)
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
    today = ScheduleClock.today
    return Date.iso8601(value) if value.match?(/\A\d{4}-/)

    weekday = value.delete_suffix("-feira")
    wday = ENGLISH_WEEKDAYS.index(weekday) || PORTUGUESE_WEEKDAYS.index(weekday)
    return today + ((wday - today.wday) % 7) if wday
    return next_day_of_month(today, value[/\d+/].to_i) if value.match?(/\A#{DAY_OF_MONTH}\z/)

    name = ENGLISH_DATE.match(value) || PORTUGUESE_DATE.match(value)
    month = (ENGLISH_MONTHS.index(name[:month]) || PORTUGUESE_MONTHS.index(name[:month])) + 1
    date = Date.new(name[:year]&.to_i || today.year, month, name[:day].to_i)
    name[:year].nil? && date < today ? date.next_year : date
  end

  def next_day_of_month(today, day)
    (0..2).each do |offset|
      month = today.beginning_of_month >> offset
      next unless Date.valid_date?(month.year, month.month, day)

      candidate = Date.new(month.year, month.month, day)
      return candidate if candidate >= today
    end
    raise Date::Error, "Invalid day of month"
  end
end
