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

  def initialize(user, now: ScheduleClock.now)
    @user = user
    @now = now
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

  private

  attr_reader :user, :now

  def cleanings(route)
    found = route.timeframe == "upcoming" ? coming_up : in_timeframe(route.timeframe)
    label = timeframe_label(route.timeframe)
    line = found.any? ? "#{count_of(found.count, 'cleaning')} #{label}." : "No cleanings #{label}."
    build("Your cleanings #{label}", [line], bookings: listed(found, newest_first: past?(route.timeframe)),
                                             links: [all_cleanings])
  end

  def summary(route)
    timeframe = route.timeframe == "upcoming" ? "this_month" : route.timeframe
    found = in_timeframe(timeframe)
    by_status = found.group(:status).count
    lines = [("#{count_of(coming_up.count, 'cleaning')} coming up." if route.timeframe == "upcoming"),
             "#{count_of(found.count, 'cleaning')}: #{status_counts(by_status)}.",
             "#{user.host? ? 'Spent' : 'Earned'} on completed cleanings: #{money(found.completed.sum(:price))}.",
             ("Next cleaning:" if next_cleaning)]
    build("Summary #{timeframe_label(timeframe)}", lines, bookings: [next_cleaning], links: [all_cleanings])
  end

  def request_cleaning(route)
    return add_property_first if properties.empty?

    period = period_for(route)
    links = chosen_properties(route).map do |property|
      ["Choose a cleaner for #{property.name}", new_host_property_booking_path(property, period.to_h)]
    end
    build("Request a cleaning", [
            "Nothing is requested yet. Open the property, pick a cleaner available for the time and confirm there.",
            (period_line(period) if period)
          ], links: links)
  end

  def post_job(route)
    return add_property_first if properties.empty?

    links = chosen_properties(route).map do |property|
      ["Post a job for #{property.name}", new_host_job_post_path(property_id: property.id)]
    end
    build("Post a job", ["Nothing is posted yet. Fill in the date, the time and the price and confirm."], links: links)
  end

  def cancel_cleaning(_route)
    open = scope(Booking).where(status: %w[pending accepted]).where(starts_at: now..).order(:starts_at).to_a
    # A mesma regra do botão Cancel Booking: o cleaner só cancela o que já aceitou.
    found = open.select { |booking| Pundit.policy!(user, booking).cancel? && booking.can_cancel?(now: now) }
    build("Cancel a cleaning", [
            "Nothing is cancelled here. Open the cleaning and use Cancel Booking, up to 4 hours before the start.",
            ("No cleaning can be cancelled right now." if found.empty?)
          ], bookings: found.first(LIMIT), links: [all_cleanings])
  end

  def review_cleaning(_route)
    found = scope(Booking).completed.where.missing(:review)
    waiting = "#{count_of(found.count, 'completed cleaning')} waiting for your review."
    build("Review a cleaning", [found.any? ? waiting : "No cleaning is waiting for a review."],
          bookings: listed(found, newest_first: true), links: [all_cleanings])
  end

  def pending_requests(_route)
    found = scope(Booking).pending.where(starts_at: now..)
    waiting = "#{count_of(found.count, 'request')} waiting. Open one to accept or decline."
    build("Requests waiting for you", [found.any? ? waiting : "No request is waiting for you."],
          bookings: listed(found, newest_first: false), links: [["See all requests", cleaner_requests_path]])
  end

  def find_jobs(_route)
    build("Find jobs", ["Find jobs lists the open jobs that fit your availability. You apply with your own price."],
          links: [["Open Find jobs", cleaner_jobs_path]])
  end

  def availability(_route)
    build("Your availability", ["Set the hours you can work on each day of the week. Hosts only see you inside them."],
          links: [["Edit availability", edit_cleaner_availability_path]])
  end

  def add_property_first
    build("Add a property first", ["You need a property before asking for a cleaning."],
          links: [["Add a property", new_host_property_path]])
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
    "The time is filled in for you: #{I18n.l(Date.iso8601(period[:cleaning_date]), format: :long)}, " \
      "#{period[:start_time]} to #{period[:end_time]}."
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
    { "upcoming" => "coming up", "past" => "in the past", "all" => "in total" }
      .fetch(timeframe) { timeframe.humanize.downcase }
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
    return "none" if by_status.empty?

    Booking.statuses.keys.filter_map do |status|
      "#{by_status[status]} #{status.humanize.downcase}" if by_status[status]
    end.to_sentence
  end

  def all_cleanings
    ["See all your cleanings", user.host? ? host_bookings_path : cleaner_bookings_path]
  end

  def count_of(count, noun)
    ActionController::Base.helpers.pluralize(count, noun)
  end

  def money(amount)
    ActionController::Base.helpers.number_to_currency(amount)
  end
end
