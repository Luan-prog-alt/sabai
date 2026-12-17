# Builds a read-only workspace briefing using the existing AssistantDesk scopes and scheduling rules.
class AssistantBriefing < AssistantDesk
  include NotificationsHelper

  Alert = Data.define(:kind, :key, :severity, :detail, :path, :subject, :requests)
  DAYS = 7

  def alerts
    return [] unless user.host? || user.cleaner?

    @alerts ||= (user.host? ? host_alerts : cleaner_alerts)
                .group_by(&:severity).values_at(:urgent, :pending, :info).compact.flatten
  end

  def actionable_alerts
    alerts.reject { |alert| alert.severity == :info }
  end

  def replacement_cancellation_ids
    alerts
    @replacement_cancellation_ids || []
  end

  def replacement_targets(excluding:)
    ids = replacement_cancellation_ids
    return [] if ids.empty?

    AssistantReplacement.new(user, now: now).targets(range: horizon, cancellation_ids: ids)
                        .group_by { |target| target.turnover.departure.reservation.id }.values
                        .filter_map do |turnover_targets|
      latest = turnover_targets.max_by { |target| target.cancellation.id }
      latest unless excluding.include?(latest.cancellation.id)
    end
  end

  def title
    copy(user.host? ? :'briefing.host_title' : :'briefing.cleaner_title')
  end

  def empty_message
    copy(:'briefing.empty')
  end

  def badge_label
    copy(:'briefing.badge', count: actionable_alerts.size)
  end

  def alert_label(alert)
    copy(:"briefing.#{alert.kind}", count: 1)
  end

  def greeting
    name = user.name.to_s.split.first
    name ? copy(:'briefing.greeting', name: name) : copy(:'briefing.greeting_generic')
  end

  def property_name(property)
    property_label(property)
  end

  def booking_label(booking)
    briefing_appointment(booking)
  end

  def turnover_explanation(turnover)
    return turnover_conflict_advice(turnover) if turnover.deficit_minutes.positive?

    copy(:'briefing.confirmed_outside_window')
  end

  def day_label(time)
    date_format = locale == :'pt-BR' ? "%d/%m/%Y" : "%b %-d, %Y"
    I18n.l(time.to_date, format: date_format, locale: locale)
  end

  private

  def host_alerts
    calendar = nil
    latest = latest_checkouts
    since = [now.to_date, *latest.values.map(&:to_date)].min
    turnovers = turnovers_in(since.in_time_zone..horizon.end, since: since) { |value| calendar = value }
    turnovers.select! { |turnover| relevant_turnover?(turnover, latest) }

    by_property = (bookings_for(:pending) + bookings_for(:cancelled)).group_by(&:property_id)
    matched_ids = Set.new
    @replacement_cancellation_ids = []
    turnover_alerts = turnovers.filter_map do |turnover|
      property_id = turnover.departure.property.id
      related = calendar.bookings_for_turnover(turnover, by_property.fetch(property_id, []))
      matched_ids.merge(related.map(&:id))
      next unless needs_attention?(turnover)

      requests = related.select(&:pending?)
      if requests.empty? && turnover.confirmed_cleanings.empty?
        @replacement_cancellation_ids.concat(related.select(&:cancelled?).map(&:id))
      end
      turnover_alert(turnover, requests)
    end

    turnover_alerts + booking_alerts(exclude_ids: matched_ids)
  end

  def latest_checkouts
    Reservation.where(property: scope(Property), check_out_at: ..now)
               .select("DISTINCT ON (property_id) property_id, check_out_at")
               .order(:property_id, check_out_at: :desc).to_h { |stay| [stay.property_id, stay.check_out_at] }
  end

  def relevant_turnover?(turnover, latest)
    departure = turnover.departure
    departure.check_out >= now ||
      (latest[departure.property.id] == departure.check_out &&
        (turnover.next_arrival.nil? || turnover.next_arrival.check_in > now))
  end

  def cleaner_alerts
    conflicts = CleanerScheduleConflicts.new(user, now: now).call(range: now.beginning_of_day..horizon.end)
    covered_requests = conflicts.flat_map(&:bookings).select(&:pending?).to_set(&:id)
    conflicts.map { |conflict| schedule_alert(conflict) } + booking_alerts(exclude_ids: covered_requests)
  end

  def horizon
    now..(now.beginning_of_day + (DAYS - 1).days).end_of_day
  end

  def turnover_alert(turnover, requests)
    departure = turnover.departure
    key = "turnover-#{departure.reservation.id}"
    if conflict?(turnover)
      Alert.new(:turnover_conflicts, key, :urgent, nil,
                host_calendar_path(date: departure.check_out.to_date), turnover, requests)
    elsif requests.any?
      Alert.new(:awaiting_confirmation, key, :pending, nil, booking_path(requests.first), turnover, requests)
    else
      path = if departure.check_out.to_date < now.to_date
               new_host_property_booking_path(departure.property)
             else
               host_turnover_search_path(turnover, now: now, prefill: true)
             end
      Alert.new(:cleaning_needed, key, :pending, nil, path, turnover, requests)
    end
  end

  def schedule_alert(conflict)
    appointment = conflict.bookings.first
    key = [conflict.kind, *conflict.bookings.map(&:id)].join("-")
    path = if conflict.bookings.one?
             booking_path(appointment)
           else
             cleaner_schedule_path(date: appointment.starts_at.to_date)
           end
    kind = if conflict.kind == :availability
             :outside_hours
           else
             conflict.pending? ? :potential_conflicts : :confirmed_conflicts
           end
    detail = schedule_conflict_line(conflict) { |booking| briefing_property_label(booking.property) }
    Alert.new(kind, key, conflict.pending? ? :pending : :urgent, detail,
              path, conflict, conflict.bookings.select(&:pending?))
  end

  def booking_alerts(exclude_ids:)
    %i[cancelled pending upcoming].flat_map do |kind|
      bookings_for(kind).filter_map do |booking|
        next if exclude_ids.include?(booking.id) || (kind == :cancelled && replaced?(booking))

        Alert.new(kind, "booking-#{booking.id}", kind == :upcoming ? :info : :pending,
                  briefing_appointment(booking), booking_path(booking), booking, [])
      end
    end
  end

  def replaced?(booking)
    replacement_bookings.fetch(booking.property_id, []).any? do |replacement|
      replacement.starts_at <= booking.starts_at && replacement.ends_at >= booking.ends_at
    end
  end

  def replacement_bookings
    @replacement_bookings ||= scope(Booking)
                              .where(status: Booking::CONFIRMED_STATUSES,
                                     property_id: bookings_for(:cancelled).map(&:property_id).uniq)
                              .where("ends_at > ?", now).group_by(&:property_id)
  end

  def bookings_for(kind)
    briefing_bookings.fetch(kind, [])
  end

  def briefing_bookings
    @briefing_bookings ||= begin
      scoped = scope(Booking)
      future = scoped.where("starts_at > ?", now)
      confirmed = scoped.where(status: Booking::CONFIRMED_STATUSES).where("ends_at > ?", now)
                        .where(starts_at: now.beginning_of_day..horizon.end)
      future.where(status: %i[pending cancelled]).or(confirmed).includes(:property)
            .order(:starts_at, :id).group_by do |booking|
        booking.status.in?(Booking::CONFIRMED_STATUSES) ? :upcoming : booking.status.to_sym
      end
    end
  end

  def briefing_appointment(booking)
    copy(:'briefing.appointment',
         property: briefing_property_label(booking.property),
         date: day_label(booking.starts_at),
         start: booking.starts_at.strftime("%H:%M"), finish: booking.ends_at.strftime("%H:%M"))
  end

  def briefing_property_label(property)
    return property_label(property) if user.host?
    return copy(:property) unless public_property_label?(property.neighborhood, property)

    # The briefing shares the workspace layout with notifications, including on restricted pages.
    I18n.with_locale(locale) { cleaner_notification_location(property) }
  end
end
