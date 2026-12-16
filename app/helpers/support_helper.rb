module SupportHelper
  TICKET_TONES = { "open" => "pending", "answered" => "accepted", "closed" => "declined" }.freeze
  CATEGORY_LABELS = {
    "question" => "Question", "failure" => "Something is not working",
    "suggestion" => "Suggestion", "complaint" => "Complaint"
  }.freeze

  def support_ticket_badge(ticket)
    tag.span(I18n.t("support.statuses.#{ticket.status}", default: ticket.status.humanize),
             class: ["sabai-booking-status", "text-nowrap", "sabai-status-#{TICKET_TONES.fetch(ticket.status)}"])
  end

  def support_category_label(category)
    CATEGORY_LABELS.fetch(category.to_s)
    I18n.t("support.categories.#{category}")
  end

  def support_category_options
    CATEGORY_LABELS.keys.map { |value| [support_category_label(value), value] }
  end

  # O ticket mostra só o imóvel e a data: o endereço nunca entra aqui.
  def support_booking_label(booking)
    "#{booking.property.name} · #{l(booking.starts_at, format: :short)}"
  end
end
