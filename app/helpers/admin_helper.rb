module AdminHelper
  STATUS_ICONS = {
    "pending" => "clock",
    "accepted" => "circle-check",
    "in_progress" => "broom",
    "completed" => "flag-checkered",
    "declined" => "ban",
    "cancelled" => "xmark"
  }.freeze

  # Linhas para o partial shared/sabai_metrics: [rótulo, valor, ícone, destaque].
  def admin_status_metrics(bookings_by_status)
    bookings_by_status.map do |status, count|
      [status.humanize, count, STATUS_ICONS.fetch(status, "calendar"), status == "pending"]
    end
  end

  # Uma área do admin só ganha link no menu quando o controller dela já existe.
  def admin_area_ready?(name)
    "Admin::#{name.to_s.camelize}Controller".safe_constantize.present?
  end
end
