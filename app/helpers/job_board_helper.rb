module JobBoardHelper
  POSITIVE_STATUSES = %w[filled accepted].freeze
  WAITING_STATUSES = %w[awaiting_payment open pending].freeze

  # Selo de status de vagas e candidaturas, com as cores que os bookings já usam.
  def job_status_badge(status)
    tone = if POSITIVE_STATUSES.include?(status)
             "sabai-status-accepted"
           elsif WAITING_STATUSES.include?(status)
             "sabai-status-pending"
           end
    tag.span(status.humanize, class: ["sabai-booking-status", "text-nowrap", tone])
  end

  # Antes da contratação o cleaner só vê tamanho e bairro, nunca nome ou endereço.
  def job_public_title(job_post)
    "#{pluralize(job_post.property.bedrooms, 'bedroom')} in #{job_post.property.neighborhood}"
  end

  def job_time_range(job_post)
    "#{l(job_post.starts_at, format: '%a, %b %-d · %-I:%M %p')} – #{l(job_post.ends_at, format: '%-I:%M %p')}"
  end

  # Distância entre o bairro do cleaner e o do imóvel, sempre em km inteiros: não revela endereço.
  def distance_label(kilometers)
    return if kilometers.nil?

    kilometers.zero? ? "Same area" : "≈ #{kilometers} km away"
  end

  # Nota média do cleaner com o total de avaliações; nada para quem ainda não foi avaliado.
  def rating_label(cleaner)
    average = cleaner.average_rating
    return if average.nil?

    "#{number_with_precision(average, precision: 1)} (#{pluralize(cleaner.reviews.size, 'review')})"
  end

  # Limites dos campos de data e hora: de agora até 12 meses à frente. Quem decide é o model.
  def schedule_field_limits
    format = "%Y-%m-%dT%H:%M"
    { min: ScheduleClock.now.strftime(format), max: ScheduleClock.latest.strftime(format) }
  end

  def featured_badge
    tag.span(class: "sabai-booking-status sabai-status-accepted text-nowrap") do
      safe_join([tag.i(class: "fa-solid fa-star", aria: { hidden: true }), " Featured"])
    end
  end
end
