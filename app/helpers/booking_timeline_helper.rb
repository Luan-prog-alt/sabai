# Linha do tempo do pedido para o host: só usa datas que o booking já guarda.
module BookingTimelineHelper
  Step = Data.define(:label, :at, :state)

  PROGRESS = %w[pending accepted in_progress completed].freeze

  def booking_timeline_steps(booking)
    steps = [[I18n.t("bookings.timeline.requested"), booking.created_at],
             [I18n.t("bookings.timeline.confirmed"), nil],
             [I18n.t("bookings.timeline.in_progress"), booking.started_at],
             [I18n.t("bookings.timeline.completed"), booking.completed_at]]
    return progress_steps(steps, PROGRESS.index(booking.status)) if PROGRESS.include?(booking.status)

    reached = booking.started_at ? 2 : 0
    progress_steps(steps.first(reached + 1), reached + 1) +
      [Step.new(I18n.t("bookings.timeline.stopped.#{booking.status}", default: booking.status.humanize), nil, :stopped)]
  end

  private

  def progress_steps(steps, current)
    steps.each_with_index.map do |(label, at), index|
      state = if index < current || (index == current && index == PROGRESS.size - 1) then :done
              elsif index == current then :current
              else :todo
              end
      Step.new(label, at, state)
    end
  end
end
