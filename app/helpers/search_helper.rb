module SearchHelper
  SEARCH_HEADINGS = {
    faq: "Help", tickets: "Support tickets", cleanings: "Cleanings",
    properties: "Properties", jobs: "Jobs", messages: "Messages"
  }.freeze

  def search_heading(group)
    SEARCH_HEADINGS.fetch(group)
    I18n.t("searches.headings.#{group}")
  end

  def search_booking_path(booking)
    current_user.host? ? host_booking_path(booking) : cleaner_booking_path(booking)
  end

  def search_job_path(job_post)
    current_user.host? ? host_job_post_path(job_post) : cleaner_job_path(job_post)
  end

  # O host vê o nome do próprio imóvel; o cleaner vê a vaga como no mural: tamanho e bairro.
  def search_job_title(job_post)
    current_user.host? ? job_post.property.name : job_public_title(job_post)
  end

  # Para instantes reais (created_at, updated_at). O horário da limpeza já é hora local: use l direto.
  def search_time(time)
    l ScheduleClock.now(at: time), format: :short
  end
end
