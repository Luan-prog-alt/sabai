# Monta a resposta do assistente sobre os dados da própria pessoa, a partir da rota do AssistantRouter.
# Tudo o que aparece vem do escopo do Pundit de quem perguntou: é o que ela já vê nas telas dela.
# O LLM não participa daqui em diante, então nenhum dado da conta sai da aplicação.
# Nada é gravado: uma ação vira um link para a tela que já existe, onde a pessoa confere e confirma.
class AssistantDesk
  include Rails.application.routes.url_helpers

  LIMIT = 6

  # lines: frases com contagens e valores. bookings: limpezas, mostradas com a linha usada nas outras telas.
  # links: [texto, caminho] para telas existentes.
  Card = Data.define(:title, :lines, :bookings, :links)

  def initialize(user, now: ScheduleClock.now, locale: :en)
    @user = user
    @now = now
    @locale = locale
  end

  # nil quando a intenção não é deste perfil: quem chama segue pela ajuda.
  def card(route)
    return nil unless AssistantRouter::INTENTS.fetch(user.role, []).include?(route.intent) && route.data?

    send(route.intent, route)
  end

  # O caminho da limpeza na área de quem perguntou.
  def booking_path(booking)
    user.host? ? host_booking_path(booking) : cleaner_booking_path(booking)
  end

  def show_property_details?(property)
    [property.name, property.neighborhood].all? { |value| public_property_label?(value, property) }
  end

  private

  attr_reader :user, :now, :locale

  def cleanings(route)
    found = route.timeframe == "upcoming" ? coming_up : in_timeframe(route.timeframe)
    label = timeframe_label(route.timeframe)
    line = copy(:cleanings_line, count: found.count, period: label)
    build(copy(:cleanings_title, period: label), [line], bookings: listed(found, newest_first: past?(route.timeframe)),
                                                         links: [all_cleanings])
  end

  def summary(route)
    timeframe = route.timeframe == "upcoming" ? "this_month" : route.timeframe
    found = in_timeframe(timeframe)
    by_status = found.group(:status).count
    lines = [(copy(:upcoming_line, count: coming_up.count) if route.timeframe == "upcoming"),
             copy(:summary_count, count: found.count, statuses: status_counts(by_status)),
             copy(user.host? ? :spent : :earned, amount: money(found.completed.sum(:price))),
             (copy(:next_cleaning) if next_cleaning)]
    build(copy(:summary_title, period: timeframe_label(timeframe)), lines, bookings: [next_cleaning],
                                                                           links: [all_cleanings])
  end

  def request_cleaning(route)
    return add_property_first if properties.empty?

    period = period_for(route)
    links = chosen_properties(route).map do |property|
      [copy(:choose_for, property: property_label(property)), new_host_property_booking_path(property, period.to_h)]
    end
    build(copy(:request_title), [
            copy(:request_line),
            (period_line(period) if period)
          ], links: links)
  end

  def post_job(route)
    return add_property_first if properties.empty?

    links = chosen_properties(route).map do |property|
      [copy(:post_for, property: property_label(property)), new_host_job_post_path(property_id: property.id)]
    end
    build(copy(:post_title), [copy(:post_line)], links: links)
  end

  def cancel_cleaning(_route)
    open = scope(Booking).where(status: %w[pending accepted]).where(starts_at: now..).order(:starts_at).to_a
    # A mesma regra do botão Cancel Booking: o cleaner só cancela o que já aceitou.
    found = open.select { |booking| Pundit.policy!(user, booking).cancel? && booking.can_cancel?(now: now) }
    build(copy(:cancel_title), [
            copy(:cancel_line),
            (copy(:no_cancel) if found.empty?)
          ], bookings: found.first(LIMIT), links: [all_cleanings])
  end

  def review_cleaning(_route)
    found = scope(Booking).completed.where.missing(:review)
    build(copy(:review_title), [copy(:review_line, count: found.count)],
          bookings: listed(found, newest_first: true), links: [all_cleanings])
  end

  def pending_requests(route)
    found = scope(Booking).pending
    found = user.host? ? in_timeframe(route.timeframe).pending : found.where(starts_at: now..)
    title = copy(user.host? ? :host_pending_title : :pending_title)
    line = copy(user.host? ? :host_pending_line : :pending_line, count: found.count)
    links = user.host? ? [all_cleanings] : [[copy(:see_requests), cleaner_requests_path]]
    build(title, [line], bookings: listed(found, newest_first: false), links: links)
  end

  def find_jobs(_route)
    build(copy(:jobs_title), [copy(:jobs_line)], links: [[copy(:open_jobs), cleaner_jobs_path]])
  end

  def availability(_route)
    build(copy(:availability_title), [copy(:availability_line)],
          links: [[copy(:edit_availability), edit_cleaner_availability_path]])
  end

  def add_property_first
    build(copy(:add_title), [copy(:add_line)], links: [[copy(:add_property), new_host_property_path]])
  end

  def build(title, lines, bookings: [], links: [])
    Card.new(title: title, lines: lines.compact, bookings: bookings.compact, links: links)
  end

  # O escopo do Pundit: host vê as limpezas dos próprios imóveis, cleaner as que são dele.
  def scope(model)
    Pundit.policy_scope!(user, model)
  end

  def properties
    @properties ||= scope(Property).order(:name, :id).to_a
  end

  # O nome citado é comparado só com os imóveis da própria pessoa. Sem nome ou sem acerto, ela escolhe.
  def chosen_properties(route)
    wanted = plain(route.property)
    matches = wanted.blank? ? [] : properties.select { |property| plain(property.name).include?(wanted) }
    (matches.one? ? matches : properties).first(LIMIT)
  end

  # Sem acento e sem caixa, mas mantendo letras de qualquer alfabeto: transliterar trocaria um nome
  # em japonês por "???", e dois nomes diferentes passariam a ser iguais.
  def plain(text)
    text.to_s.unicode_normalize(:nfkd).gsub(/\p{Mn}/, "").downcase.squish
  end

  # Só um período completo e possível vira pré-preenchimento: data futura, início e fim no mesmo dia.
  def period_for(route)
    return nil unless route.date && route.start_time

    finish = route.end_time || default_end(route.start_time)
    return nil unless finish && finish > route.start_time

    { cleaning_date: route.date.iso8601, start_time: route.start_time, end_time: finish }
  end

  def default_end(start_time)
    hour, minute = start_time.split(":").map(&:to_i)
    total = (hour * 60) + minute + 120
    format("%<hour>02d:%<minute>02d", hour: total / 60, minute: total % 60) if total < 24 * 60
  end

  def period_line(period)
    date = Date.iso8601(period.fetch(:cleaning_date))
    formatted = locale == :'pt-BR' ? date.strftime("%d/%m/%Y") : I18n.l(date, format: :long, locale: locale)
    copy(:period_line, date: formatted, start: period[:start_time], finish: period[:end_time])
  end

  def in_timeframe(timeframe)
    range = range_for(timeframe)
    range ? scope(Booking).where(starts_at: range) : scope(Booking)
  end

  def range_for(timeframe)
    day = now.beginning_of_day
    { "upcoming" => now.., "past" => ...now, "today" => day.all_day, "tomorrow" => day.tomorrow.all_day,
      "this_week" => day.all_week, "next_week" => day.next_week.all_week, "this_month" => day.all_month,
      "last_month" => day.last_month.all_month }[timeframe]
  end

  def past?(timeframe)
    %w[past last_month all].include?(timeframe)
  end

  def timeframe_label(timeframe)
    copy(:"periods.#{timeframe}")
  end

  def listed(found, newest_first:)
    found.includes(:property).order(starts_at: newest_first ? :desc : :asc).limit(LIMIT).to_a
  end

  def next_cleaning
    return @next_cleaning if defined?(@next_cleaning)

    @next_cleaning = coming_up.includes(:property).order(:starts_at).first
  end

  # O que ainda não terminou: inclui a limpeza que já começou e está em andamento.
  def coming_up
    scope(Booking).where(status: Booking::ACTIVE_STATUSES, ends_at: now..)
  end

  def status_counts(by_status)
    return copy(:none) if by_status.empty?

    Booking.statuses.keys.filter_map do |status|
      "#{by_status[status]} #{copy(:"statuses.#{status}")}" if by_status[status]
    end.to_sentence(locale: locale)
  end

  def all_cleanings
    [copy(:see_cleanings), user.host? ? host_bookings_path : cleaner_bookings_path]
  end

  def property_label(property)
    public_property_label?(property.name, property) ? property.name : copy(:property)
  end

  def public_property_label?(value, property)
    label = ContactFilter.normalize(value).squish.downcase
    address = ContactFilter.normalize(property.address).squish.downcase
    return false if address.present? && label.include?(address)

    !AssistantGuard.reason_for(value.to_s)
  end

  def copy(key, **values)
    I18n.t("sabai_chat.desk.#{key}", locale: locale, **values)
  end

  def money(amount)
    ActionController::Base.helpers.number_to_currency(amount)
  end
end
