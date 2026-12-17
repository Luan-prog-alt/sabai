# Monta a resposta do assistente sobre os dados da própria pessoa, a partir da rota do AssistantRouter.
# Tudo o que aparece vem do escopo do Pundit de quem perguntou: é o que ela já vê nas telas dela.
# A recomendação usa apenas os dados limitados pelo CleanerRecommender.
# Este objeto só lê os dados. O controller trata a confirmação explícita de uma proposta de substituição.
class AssistantDesk
  include Rails.application.routes.url_helpers
  include Host::CalendarsHelper

  LIMIT = 6

  # lines: frases com contagens e valores. bookings: limpezas, mostradas com a linha usada nas outras telas.
  # links: [texto, caminho] para telas existentes.
  Card = Data.define(:title, :lines, :bookings, :links, :map_entries, :offer, :profile)

  module CleaningNeeds
    private

    def cleaning_needed(route)
      turnovers = needed_turnovers(route.timeframe)
      if selection["pending_only"]
        turnovers = turnovers.select do |turnover|
          turnover.related_cleanings.any? { |booking| booking.pending? && booking.starts_at > now }
        end
      end
      lines = turnovers.map { |turnover| cleaning_needed_line(turnover) }
      period = cleaning_timeframe_label(route.timeframe)
      title_key = selection["pending_only"] ? :context_pending_turnovers : :cleaning_needed_title
      empty_key = selection["pending_only"] ? :context_pending_turnovers_empty : :cleaning_needed_empty
      lines = [copy(empty_key, period: period)] if lines.empty?
      links = turnovers.map do |turnover|
        label = copy(:find_cleaners_for, property: property_label(turnover.departure.property))
        [label, host_turnover_search_path(turnover)]
      end
      build(copy(title_key, period: period), lines, links: links)
    end

    # Reuse the Host calendar calculation and the overview's attention rule for turnovers.
    def needed_turnovers(timeframe)
      turnovers_for(timeframe).select { |turnover| needs_attention?(turnover) }
    end

    def turnovers_for(timeframe)
      turnovers_in(range_for(timeframe))
    end

    def turnovers_in(range, since: now.to_date)
      first_day, last_day = cleaning_needed_days(range, since: since)
      return [] unless first_day && last_day

      days = first_day..last_day
      calendar = HostCalendar.new(properties: scope(Property), bookings: scope(Booking), date: first_day, days: days)
      yield calendar if block_given?
      departure_dates = calendar.departure_dates.select { |day| days.cover?(day) }
      departure_dates.flat_map { |day| calendar.turnovers(day) }.select do |turnover|
        check_out = turnover.departure.check_out
        (!range || range.cover?(check_out)) && check_out <= ScheduleClock.latest
      end
    end

    def conflict?(turnover)
      turnover.event.in?(%i[turnover_conflict cleaning_conflict])
    end

    def needs_attention?(turnover)
      conflict?(turnover) || turnover.confirmed_cleanings.empty?
    end

    def cleaning_timeframe_label(timeframe)
      copy(:"cleaning_periods.#{timeframe}")
    end

    def cleaning_needed_days(range, since:)
      from = [range&.begin&.to_date, since].compact.max
      until_date = [range&.end&.to_date, ScheduleClock.latest.to_date].compact.min
      return if until_date < from

      [from, until_date]
    end

    def cleaning_needed_line(turnover)
      departure = turnover.departure
      arrival = turnover.next_arrival
      checkin = arrival ? cleaning_needed_checkin(arrival) : copy(:cleaning_needed_no_checkin)
      window = if turnover.available_minutes
                 copy(:cleaning_needed_window, duration: calendar_duration(turnover.available_minutes))
               else
                 copy(:cleaning_needed_window_unknown)
               end
      copy(:cleaning_needed_item,
           property: property_label(departure.property),
           checkout: I18n.l(departure.check_out, format: "%H:%M", locale: locale),
           checkin: checkin, window: window, status: cleaning_needed_status(turnover))
    end

    def cleaning_needed_checkin(arrival)
      format = locale == :'pt-BR' ? "%d/%m/%Y, %H:%M" : "%b %-d, %H:%M"
      time = I18n.l(arrival.check_in, format: format, locale: locale)
      copy(:cleaning_needed_next_checkin, time: time)
    end
  end

  module ReplacementNeeds
    private

    def replace_cleaning(route)
      planner = AssistantReplacement.new(user, now: now)
      period = route.date&.in_time_zone&.all_day || range_for(route.timeframe) || (now..ScheduleClock.latest)
      candidates = planner.targets(range: period, property_id: selection["property_id"])
      title = copy(:replacement_title)
      return build(title, [copy(:replacement_missing)]) if candidates.empty?
      return build(title, [copy(:replacement_multiple)], links: [all_cleanings]) if candidates.many?

      replacement_card(candidates.first, planner: planner)
    end

    public

    def replacement_card(target, planner: AssistantReplacement.new(user, now: now), prepared: nil)
      title = copy(:replacement_title)
      turnover = target.turnover
      property = turnover.departure.property
      date = turnover.departure.check_out.to_date
      cancellation = replacement_cancellation(target, date, property)
      calendar = [copy(:turnover_conflicts_calendar_link, property: property_label(property)),
                  host_calendar_path(date: date)]
      window = planner.window_for(turnover)
      return replacement_without_window(title, cancellation, turnover, calendar) unless window

      cleaner = planner.prepared_candidate(target, window, prepared) || planner.recommend(target, window)&.cleaner
      return build(title, [cancellation, copy(:replacement_no_candidate)], links: [calendar]) unless cleaner

      build(title, [cancellation, *replacement_match_lines(property, cleaner, window)])
        .with(offer: planner.offer(target, window, cleaner), profile: replacement_profile(property, cleaner))
    end

    private

    def replacement_cancellation(target, date, property)
      name = target.cancellation.cleaner.name
      named = name.present? && !AssistantGuard.reason_for(name)
      key = named ? :replacement_cancelled_by : :replacement_cancelled
      copy(key, property: property_label(property), cleaner: name,
                date: I18n.l(date, format: :day_month_year, locale: locale),
                start: target.cancellation.starts_at.strftime("%H:%M"),
                finish: target.cancellation.ends_at.strftime("%H:%M"))
    end

    def replacement_profile(property, cleaner)
      name = AssistantGuard.reason_for(cleaner.name.to_s) ? copy(:replacement_cleaner) : cleaner.name
      [name.presence || copy(:replacement_cleaner), host_property_cleaner_profile_path(property, cleaner)]
    end

    def replacement_match_lines(property, cleaner, window)
      price = I18n.with_locale(locale) { money(cleaner.price_per_cleaning) }
      match = copy(:replacement_match, start: window.first.strftime("%H:%M"), finish: window.last.strftime("%H:%M"),
                                       price: price)
      distance = property.distance_km_to(cleaner)
      proximity = copy(:replacement_distance, distance: distance) if distance
      [match, proximity]
    end

    def replacement_without_window(title, cancellation, turnover, calendar)
      arrival = turnover.next_arrival
      return build(title, [cancellation, copy(:replacement_unavailable)], links: [calendar]) unless arrival

      start = [turnover.departure.check_out, now.beginning_of_minute + 1.minute].max
      earliest = start + turnover.required_minutes.minutes
      shortage = ((earliest - arrival.check_in) / 60).ceil
      if shortage.positive?
        time = I18n.l(earliest, format: :day_month_time, locale: locale)
        advice = copy(:replacement_adjust_checkin, time: time, shortage: calendar_duration(shortage))
      end
      lines = [cancellation, (turnover_conflict_line(turnover) if conflict?(turnover)), advice]
      lines << copy(:replacement_unavailable) if lines.compact.one?
      build(title, lines, links: [calendar])
    end
  end

  module TurnoverConflicts
    private

    def turnover_conflicts(route)
      turnovers = conflicted_turnovers(route.timeframe)
      period = cleaning_timeframe_label(route.timeframe)
      lines = turnovers.map { |turnover| turnover_conflict_line(turnover) }
      lines = [copy(:turnover_conflicts_empty, period: period)] if lines.empty?
      links = turnovers.flat_map do |turnover|
        departure = turnover.departure
        property = property_label(departure.property)
        action = [copy(:turnover_conflicts_find_cleaners, property: property),
                  host_turnover_search_path(turnover, now: now, prefill: true)]
        calendar = [copy(:turnover_conflicts_calendar_link, property: property),
                    host_calendar_path(date: departure.check_out.to_date)]
        [action, calendar]
      end
      build(copy(:turnover_conflicts_title, period: period), lines, links: links)
    end

    def conflicted_turnovers(timeframe)
      turnovers_for(timeframe).select { |turnover| conflict?(turnover) }
    end

    def turnover_conflict_line(turnover)
      departure = turnover.departure
      reason_key = if turnover.event == :cleaning_conflict
                     :turnover_conflicts_cleaning_conflict
                   else
                     :turnover_conflicts_window_conflict
                   end
      copy(:turnover_conflicts_item,
           property: property_label(departure.property),
           checkout: I18n.l(departure.check_out, format: "%H:%M", locale: locale),
           checkin: turnover_checkin(turnover), window: turnover_window(turnover),
           shortage: turnover_shortage(turnover), reason: copy(reason_key), advice: turnover_conflict_advice(turnover))
    end

    def turnover_checkin(turnover)
      arrival = turnover.next_arrival
      arrival ? cleaning_needed_checkin(arrival) : copy(:cleaning_needed_no_checkin)
    end

    def turnover_window(turnover)
      return copy(:cleaning_needed_window_unknown) unless turnover.available_minutes

      copy(:cleaning_needed_window, duration: calendar_duration(turnover.available_minutes))
    end

    def turnover_shortage(turnover)
      return copy(:turnover_conflicts_no_shortage) unless turnover.deficit_minutes.positive?

      copy(:turnover_conflicts_shortage, duration: calendar_duration(turnover.deficit_minutes))
    end

    def turnover_conflict_advice(turnover)
      key = if turnover.suggested_cleaning_window(now: now).nil?
              :turnover_conflicts_no_safe_window_advice
            elsif turnover.deficit_minutes.positive?
              :turnover_conflicts_short_window_advice
            else
              :turnover_conflicts_cleaning_advice
            end
      copy(key)
    end
  end

  module ContextSelection
    def context_property(name)
      wanted = plain(name)
      return if wanted.blank?

      candidates = user.host? ? properties : Property.where(id: scope(Booking).select(:property_id))
      exact = candidates.select { |property| plain(property.name) == wanted }
      return exact.first if exact.one?
      return if exact.any?

      matches = matching_properties(candidates, wanted)
      matches.first if matches.one?
    end

    private

    def matching_properties(candidates, wanted)
      wanted.blank? ? [] : candidates.select { |property| plain(property.name).include?(wanted) }
    end

    def cleanings(route)
      found = route.timeframe == "upcoming" ? coming_up : in_timeframe(route.timeframe)
      found = found.pending.where("starts_at > ?", now) if selection["pending_only"]
      label = timeframe_label(route.timeframe)
      title_key, line_key = cleaning_copy
      line = copy(line_key, count: found.count, period: label)
      build(copy(title_key, period: label), [line], bookings: listed(found, newest_first: past?(route.timeframe)),
                                                    links: [all_cleanings])
    end

    def cleaning_copy
      return %i[context_pending_title context_pending_line] if selection["pending_only"]
      return %i[context_booking_title context_booking_line] if selection["booking_id"]

      %i[cleanings_title cleanings_line]
    end

    def scope(model)
      relation = Pundit.policy_scope!(user, model)
      property_id = selection["property_id"]
      return relation.where(id: property_id) if model == Property && property_id
      return relation unless model == Booking

      relation = relation.where(property_id: property_id) if property_id
      ids = selection["booking_id"] || selection["booking_ids"]
      ids ? relation.where(id: ids) : relation
    end
  end

  include ContextSelection
  include CleaningNeeds
  include ReplacementNeeds
  include TurnoverConflicts
  include AssistantFinancialSummaries
  include AssistantCleanerSchedule

  def initialize(user, now: ScheduleClock.now, locale: :en, selection: {})
    @user = user
    @now = now
    @locale = locale
    @selection = selection
  end

  # nil quando a intenção não é deste perfil: quem chama segue pela ajuda.
  def card(route)
    return nil unless AssistantRouter.supports?(user.role, route.intent) && route.data?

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

  attr_reader :user, :now, :locale, :selection

  def cleaning_needed_status(turnover)
    statuses = []
    related = turnover.related_cleanings
    statuses << copy(:cleaning_needed_unassigned) if related.empty?
    statuses << copy(:cleaning_needed_pending) if related.any?(&:pending?)
    statuses << copy(:cleaning_needed_confirmed) if turnover.confirmed_cleanings.any?(&:accepted?)
    statuses << copy(:cleaning_needed_in_progress) if turnover.confirmed_cleanings.any?(&:in_progress?)
    statuses << copy(:cleaning_needed_completed) if turnover.confirmed_cleanings.any?(&:completed?)
    if turnover.event.in?(%i[turnover_conflict cleaning_conflict])
      conflict_key = if turnover.event == :cleaning_conflict
                       :cleaning_needed_cleaning_conflict
                     else
                       :cleaning_needed_turnover_conflict
                     end
      statuses << copy(conflict_key)
    end
    statuses.to_sentence(locale: locale)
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
    found = open.select do |booking|
      Pundit.policy!(user, booking).cancel? && booking.can_cancel?(actor: user, now: now)
    end
    build(copy(:cancel_title), [
            copy(user.cleaner? ? :cleaner_cancel_line : :cancel_line),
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
    title = if user.host?
              copy(:host_pending_title, period: cleaning_timeframe_label(route.timeframe))
            else
              copy(:pending_title)
            end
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

  def build(title, lines, bookings: [], links: [], map_entries: [])
    Card.new(title: title, lines: lines.compact, bookings: bookings.compact, links: links, map_entries: map_entries,
             offer: nil, profile: nil)
  end

  def properties
    @properties ||= scope(Property).order(:name, :id).to_a
  end

  # O nome citado é comparado só com os imóveis da própria pessoa. Sem nome ou sem acerto, ela escolhe.
  def chosen_properties(route)
    matches = matching_properties(properties, plain(route.property))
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
      "next_month" => day.next_month.all_month, "last_month" => day.last_month.all_month }[timeframe]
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
