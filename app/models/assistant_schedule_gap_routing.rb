module AssistantScheduleGapRouting
  GAP_DATE = /\b\d{4}-\d{2}-\d{2}\b/
  GAP_QUESTION = /\A(?:(?:show\ me|list|what\ are|do\ i\ have|mostre|liste|quais(?:\ sao)?|tenho)\ )?
                  (?:(?:my\ |meus\ |minhas\ )?(?:schedule\ gaps|free\ (?:time|slots|hours)|open\ slots|
                  horarios\ (?:livres|disponiveis)|janelas\ livres)(?:\ eu\ tenho)?|
                  when\ am\ i\ free|am\ i\ free|quando\ estou\ livre|estou\ livre)\z/x

  private

  def schedule_gaps(phrase, periods)
    dates = phrase.scan(GAP_DATE)
    subject = phrase.gsub(GAP_DATE, "")
    periods.each_value { |pattern| subject = subject.sub(/\b#{pattern}\b/, "") }
    subject = subject.sub(/\b(?:upcoming|proximos?|proximas?)\b/, "")
    subject = subject.strip.sub(/\s+(?:(?:on|for|in|em|no|na|para o)(?: dia)?|dia)\z/, "")
    return unless GAP_QUESTION.match?(subject.squish)
    return :clarification if dates.size + periods.size > 1

    date = Date.iso8601(dates.first) if dates.any?
    plan("schedule_gaps", periods.first&.first || "upcoming", {}, date: date)
  rescue Date::Error
    :clarification
  end
end
